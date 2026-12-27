import Foundation

// Cleaner后台助手 cn.yohal.Cleaner.Agent
// 由 ServiceManagement 以 LaunchAgent 方式注册。职责：
// 1. 通过 XPC (mach service) 向主应用报告状态；
// 2. 每小时检查启动磁盘可用空间，低于阈值时写状态文件（通知由主应用发送，避免助手抢权限）。
// 普通用户权限运行，不删除任何文件。

private let cleanerReleaseVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"

@objc protocol YohalAgentProtocol {
    func ping(reply: @escaping (String) -> Void)
    func diskStatus(reply: @escaping (Int64, Int64) -> Void)
}

final class AgentService: NSObject, YohalAgentProtocol {
    func ping(reply: @escaping (String) -> Void) {
        reply("YohalCleaner Agent \(cleanerReleaseVersion) 运行中，PID \(ProcessInfo.processInfo.processIdentifier)")
    }
    func diskStatus(reply: @escaping (Int64, Int64) -> Void) {
        var stat = statfs()
        if statfs("/", &stat) == 0 {
            reply(Int64(stat.f_blocks) * Int64(stat.f_bsize),
                  Int64(stat.f_bavail) * Int64(stat.f_bsize))
        } else {
            reply(0, 0)
        }
    }
}

final class AgentDelegate: NSObject, NSXPCListenerDelegate {
    private let service = AgentService()
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: YohalAgentProtocol.self)
        connection.exportedObject = service
        connection.resume()
        return true
    }
}

func writeStatusFile() {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("YohalCleaner")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var stat = statfs()
    var free: Int64 = 0
    if statfs("/", &stat) == 0 { free = Int64(stat.f_bavail) * Int64(stat.f_bsize) }
    let payload: [String: Any] = [
        "agent": "cn.yohal.Cleaner.Agent",
        "version": cleanerReleaseVersion,
        "pid": ProcessInfo.processInfo.processIdentifier,
        "diskFreeBytes": free,
        "lowDisk": free > 0 && free < 10 * 1024 * 1024 * 1024,
        "updatedAt": ISO8601DateFormatter().string(from: Date()),
    ]
    if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) {
        try? data.write(to: dir.appendingPathComponent("agent-status.json"), options: .atomic)
    }
}

let delegate = AgentDelegate()
let listener = NSXPCListener(machServiceName: "cn.yohal.Cleaner.Agent")
listener.delegate = delegate
listener.resume()

writeStatusFile()
let timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in writeStatusFile() }
RunLoop.main.add(timer, forMode: .common)
RunLoop.main.run()
