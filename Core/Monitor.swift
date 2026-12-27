import Foundation
import Darwin

public struct SystemSnapshot {
    public var cpuUsage: Double = 0          // 0...1
    public var memoryUsed: Int64 = 0
    public var memoryTotal: Int64 = 0
    public var disk: DiskUsage = DiskUsage(total: 0, free: 0)
    public var netInPerSec: Double = 0
    public var netOutPerSec: Double = 0
    public var uptime: TimeInterval = 0
}

public final class SystemMonitor {
    private var prevCPUTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var prevNet: (inBytes: UInt64, outBytes: UInt64, time: Date)?

    public init() {}

    public func snapshot() -> SystemSnapshot {
        var snap = SystemSnapshot()
        snap.cpuUsage = cpuUsage()
        let mem = memory()
        snap.memoryUsed = mem.used; snap.memoryTotal = mem.total
        snap.disk = Scanner.diskUsage()
        let net = networkRates()
        snap.netInPerSec = net.0; snap.netOutPerSec = net.1
        snap.uptime = ProcessInfo.processInfo.systemUptime
        return snap
    }

    private func cpuUsage() -> Double {
        var cpuCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                         &cpuCount, &cpuInfo, &cpuInfoCount)
        guard result == KERN_SUCCESS, let info = cpuInfo else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(cpuInfoCount) * vm_size_t(MemoryLayout<integer_t>.size))
        }
        var user: UInt64 = 0, system: UInt64 = 0, idle: UInt64 = 0, nice: UInt64 = 0
        let stride = Int(CPU_STATE_MAX)
        for i in 0..<Int(cpuCount) {
            let base = i * stride
            user += UInt64(info[base + Int(CPU_STATE_USER)])
            system += UInt64(info[base + Int(CPU_STATE_SYSTEM)])
            idle += UInt64(info[base + Int(CPU_STATE_IDLE)])
            nice += UInt64(info[base + Int(CPU_STATE_NICE)])
        }
        defer { prevCPUTicks = (user, system, idle, nice) }
        guard let prev = prevCPUTicks else { return 0 }
        let du = Double(user &- prev.user), ds = Double(system &- prev.system)
        let di = Double(idle &- prev.idle), dn = Double(nice &- prev.nice)
        let total = du + ds + di + dn
        guard total > 0 else { return 0 }
        return min(1, max(0, (du + ds + dn) / total))
    }

    private func memory() -> (used: Int64, total: Int64) {
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = Int64(vm_kernel_page_size)
        let used = (Int64(stats.active_count) + Int64(stats.wire_count)
                    + Int64(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }

    private func networkRates() -> (Double, Double) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0) }
        defer { freeifaddrs(ifaddr) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            if flags & IFF_LOOPBACK == 0, let data = cur.pointee.ifa_data {
                let stats = data.assumingMemoryBound(to: if_data.self).pointee
                inBytes += UInt64(stats.ifi_ibytes)
                outBytes += UInt64(stats.ifi_obytes)
            }
            ptr = cur.pointee.ifa_next
        }
        let now = Date()
        defer { prevNet = (inBytes, outBytes, now) }
        guard let prev = prevNet else { return (0, 0) }
        let dt = now.timeIntervalSince(prev.time)
        guard dt > 0.1 else { return (0, 0) }
        return (Double(inBytes &- prev.inBytes) / dt, Double(outBytes &- prev.outBytes) / dt)
    }

    public struct ProcessInfoRow: Identifiable {
        public var id: Int { pid }
        public let pid: Int
        public let name: String
        public let cpuPercent: Double
        public let memoryBytes: Int64
    }

    /// 通过 /bin/ps 获取占用最高的进程（真实数据）。
    public static func topProcesses(limit: Int = 12) -> [ProcessInfoRow] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-arcwwxo", "pid=,%cpu=,rss=,comm="]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        guard (try? proc.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        var rows: [ProcessInfoRow] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int(parts[0]),
                  let cpu = Double(parts[1]), let rssKB = Int64(parts[2]) else { continue }
            let name = (String(parts[3]) as NSString).lastPathComponent
            rows.append(ProcessInfoRow(pid: pid, name: name, cpuPercent: cpu,
                                       memoryBytes: rssKB * 1024))
            if rows.count >= limit { break }
        }
        return rows
    }
}
