import SwiftUI
import AppKit

struct MonitorView: View {
    @EnvironmentObject var state: AppState
    @State private var cpuHistory: [Double] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("系统监控", "System Monitor")).font(.title2).bold()
                        Text(tr("每 2 秒刷新 · 已运行 \(uptimeText)", "Updates every 2 seconds · Uptime \(uptimeText)")).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { state.refreshProcesses() } label: {
                        Label(tr("刷新进程", "Refresh Processes"), systemImage: "arrow.clockwise")
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    gaugeCard(title: "CPU", icon: "cpu", fraction: state.snapshot.cpuUsage,
                              detail: tr("\(Int(state.snapshot.cpuUsage * 100))% 使用率", "\(Int(state.snapshot.cpuUsage * 100))% used"))
                    gaugeCard(title: tr("内存", "Memory"), icon: "memorychip",
                              fraction: state.snapshot.memoryTotal > 0
                                  ? Double(state.snapshot.memoryUsed) / Double(state.snapshot.memoryTotal) : 0,
                              detail: "\(formatBytes(state.snapshot.memoryUsed)) / \(formatBytes(state.snapshot.memoryTotal))")
                    gaugeCard(title: tr("磁盘", "Disk"), icon: "internaldrive", fraction: state.snapshot.disk.usedFraction,
                              detail: tr("可用 \(formatBytes(state.snapshot.disk.free))", "\(formatBytes(state.snapshot.disk.free)) available"))
                    VStack(alignment: .leading, spacing: 8) {
                        Label(tr("网络", "Network"), systemImage: "network").font(.headline)
                        HStack {
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Brand.primary)
                            Text(tr("下载 \(formatBytes(Int64(state.snapshot.netInPerSec)))/s", "Down @0/s")).monospacedDigit()
                        }
                        HStack {
                            Image(systemName: "arrow.up.circle.fill").foregroundStyle(Brand.primary)
                            Text(tr("上传 \(formatBytes(Int64(state.snapshot.netOutPerSec)))/s", "Up @0/s")).monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                }

                Text(tr("占用最高的进程", "Top Processes")).font(.headline)
                if state.topProcesses.isEmpty {
                    Text(tr("点击「刷新进程」读取当前进程占用。", "Click Refresh Processes to see current usage.")).font(.callout).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(state.topProcesses) { proc in
                            HStack {
                                Text(proc.name).lineLimit(1)
                                Text("PID \(proc.pid)").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "%.1f%% CPU", proc.cpuPercent)).monospacedDigit()
                                    .frame(width: 90, alignment: .trailing)
                                Text(formatBytes(proc.memoryBytes)).monospacedDigit()
                                    .frame(width: 90, alignment: .trailing)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                            Divider()
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(22)
        }
        .onAppear { state.refreshProcesses() }
    }

    private var uptimeText: String {
        let s = Int(state.snapshot.uptime)
        return tr("\(s / 86400) 天 \((s % 86400) / 3600) 小时", "\(s / 86400) days \((s % 86400) / 3600) hours")
    }

    private func gaugeCard(title: String, icon: String, fraction: Double, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline)
            ProgressView(value: min(1, max(0, fraction)))
                .tint(fraction > 0.9 ? .red : fraction > 0.75 ? .orange : Brand.primary)
            Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct MaintenanceView: View {
    @EnvironmentObject var state: AppState
    @State private var running: String?
    @State private var message = ""
    @State private var shredPath = ""
    @State private var confirmShred = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("系统维护", "Maintenance")).font(.title2).bold()
                    Text(tr("需要管理员权限的任务会弹出系统标准授权对话框。", "macOS will request approval for tasks that require administrator privileges."))
                        .font(.callout).foregroundStyle(.secondary)
                }

                taskRow(icon: "network", title: tr("刷新 DNS 缓存", "Flush DNS Cache"),
                        detail: tr("执行 dscacheutil -flushcache 并通知 mDNSResponder（需管理员授权）", "Run dscacheutil -flushcache and notify mDNSResponder (admin required)"),
                        id: "dns") { runAdmin("dscacheutil -flushcache; killall -HUP mDNSResponder", name: tr("刷新 DNS 缓存", "Flush DNS Cache")) }

                taskRow(icon: "memorychip", title: tr("释放非活跃内存", "Free Inactive Memory"),
                        detail: tr("执行 purge（需管理员授权，短暂卡顿属正常）", "Run purge (admin required). Your Mac may pause briefly."),
                        id: "purge") { runAdmin("purge", name: tr("释放内存", "Free Memory")) }

                taskRow(icon: "textformat", title: tr("清理用户字体缓存", "Clear User Font Cache"),
                        detail: tr("删除 ~/Library/Caches/com.apple.FontRegistry 并移入废纸篓", "Move ~/Library/Caches/com.apple.FontRegistry to Trash"),
                        id: "font") {
                    let path = FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Library/Caches/com.apple.FontRegistry").path
                    let outcome = Cleaner.trash(paths: [path])
                    message = outcome.removedPaths.isEmpty ? tr("字体缓存不存在或清理失败", "Font cache missing or cleanup failed") : tr("字体缓存已移入废纸篓", "Font cache moved to Trash")
                    record(tr("清理字体缓存", "Clear Font Cache"))
                }

                taskRow(icon: "clock.arrow.2.circlepath", title: tr("查看 Time Machine 本地快照", "Time Machine Snapshots"),
                        detail: tr("列出本地快照数量（只读，不删除）", "Count local snapshots without deleting them"),
                        id: "tm") {
                    Task.detached {
                        let out = Self.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"])
                        let count = out.split(separator: "\n").filter { $0.contains("com.apple.TimeMachine") }.count
                        await MainActor.run { message = tr("本地快照共 \(count) 个（在系统设置中管理）", "\(count) local snapshots. Manage them in System Settings.") }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Label(tr("文件粉碎（安全删除）", "File Shredder"), systemImage: "flame").font(.headline)
                    Text(tr("先以随机数据覆写再删除。注意：在 SSD 与 APFS 上，覆写不保证物理介质层面的彻底擦除；真正敏感数据请依赖 FileVault 全盘加密。", "Overwrite with random data before deleting. Overwriting cannot guarantee physical erasure on SSDs or APFS. Use FileVault for sensitive data."))
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        TextField(tr("选择要粉碎的文件或文件夹", "Select a file or folder to shred"), text: $shredPath)
                            .textFieldStyle(.roundedBorder)
                        Button(tr("选择…", "Choose…")) {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = true
                            panel.canChooseDirectories = true
                            if panel.runModal() == .OK { shredPath = panel.url?.path ?? "" }
                        }
                        Button(role: .destructive) { confirmShred = true } label: {
                            Label(tr("粉碎", "Shred"), systemImage: "flame")
                        }
                        .disabled(shredPath.isEmpty)
                    }
                }
                .padding(16)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))

                if !message.isEmpty {
                    HStack {
                        Image(systemName: "info.circle").foregroundStyle(Brand.primary)
                        Text(message).font(.callout)
                    }
                }
            }
            .padding(22)
        }
        .confirmationDialog(tr("永久粉碎该文件？", "Permanently shred this item?"), isPresented: $confirmShred, titleVisibility: .visible) {
            Button(tr("覆写并删除", "Overwrite and Delete"), role: .destructive) {
                let path = shredPath
                Task.detached {
                    do {
                        try Cleaner.shred(path: path)
                        await MainActor.run {
                            message = tr("已粉碎：\((path as NSString).lastPathComponent)", "Shredded: \((path as NSString).lastPathComponent)")
                            shredPath = ""
                            record(tr("文件粉碎", "Shred File"))
                        }
                    } catch {
                        await MainActor.run { message = tr("粉碎失败：\(error.localizedDescription)", "Shredding failed: \(error.localizedDescription)") }
                    }
                }
            }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("此操作不可恢复，不经过废纸篓。", "This skips Trash and cannot be undone."))
        }
    }

    private func taskRow(icon: String, title: String, detail: String, id: String,
                         action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(Brand.primary).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if running == id { ProgressView().controlSize(.small) }
            Button(tr("执行", "Run")) { action() }.disabled(running != nil)
        }
        .padding(14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }

    private func record(_ detail: String) {
        HistoryStore.shared.append(HistoryRecord(date: Date(), kind: "维护", detail: detail, bytes: 0))
        state.history = HistoryStore.shared.load()
    }

    private func runAdmin(_ command: String, name: String) {
        running = name
        Task.detached {
            let script = "do shell script \"\(command)\" with administrator privileges"
            let out = Self.run("/usr/bin/osascript", ["-e", script])
            await MainActor.run {
                running = nil
                let failed = out.contains("error") || out.contains("User canceled")
                message = failed
                    ? tr("\(name)未执行（已取消或失败）", "\(name) canceled or failed") : tr("\(name)完成", "\(name) complete")
                if !failed { record(name) }
            }
        }
    }

    nonisolated static func run(_ path: String, _ args: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        guard (try? proc.run()) != nil else { return "error" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

struct PrivacyView: View {
    @EnvironmentObject var state: AppState
    @State private var items: [ScanItem] = []
    @State private var scanned = false
    @State private var scanning = false
    @State private var confirm = false
    @State private var message = ""

    var body: some View {
        VStack(spacing: 0) {
            if !items.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("隐私管理", "Privacy")).font(.title2).bold()
                        Text(tr("浏览器缓存与本地存储。清理前请先退出对应浏览器。", "Quit browsers before cleaning their caches and local storage."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) { confirm = true } label: {
                        Label(tr("清理全部（移入废纸篓）", "Move All to Trash"), systemImage: "trash")
                    }
                    .disabled(items.isEmpty)
                    Button { scan() } label: {
                        Label(scanning ? tr("扫描中…", "Scanning…") : tr("重新扫描", "Scan Again"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.primary)
                    .disabled(scanning)
                }
                .padding(18)
                Divider()
            }
            if scanning {
                VStack(spacing: 14) { ProgressView().controlSize(.large); Text(tr("正在统计浏览器数据…", "Checking browser data…")).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                ScanPrompt(icon: "hand.raised.fill", title: tr("隐私管理", "Privacy"),
                           explanation: tr("检查 Safari、Chrome 和 Firefox 的缓存占用。清理前请退出浏览器。", "Check cache sizes for Safari, Chrome and Firefox. Quit browsers before cleaning."),
                           completed: scanned) { scan() }
            } else {
                List(items) { item in
                    HStack {
                        Image(systemName: "globe").foregroundStyle(Brand.primary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).lineLimit(1)
                            Text(item.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(formatBytes(item.size)).bold().monospacedDigit()
                    }
                }
                .listStyle(.inset)
            }
            if !message.isEmpty {
                Divider()
                Text(message).font(.callout).padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .modifier(ConfirmTrashModifier(presented: $confirm, count: items.count,
                                       bytes: items.reduce(0) { $0 + $1.size }) {
            let paths = items.map(\.path)
            Task.detached {
                let outcome = Cleaner.trash(paths: paths)
                await MainActor.run {
                    message = tr("已处理 \(outcome.removedPaths.count) 项", "Processed \(outcome.removedPaths.count) items")
                        + (outcome.failedPaths.isEmpty ? "" : tr("，\(outcome.failedPaths.count) 项失败（浏览器可能正在运行）", ", \(outcome.failedPaths.count) failed. A browser may still be running."))
                    items = []
                }
            }
        })
    }

    private func scan() {
        message = ""
        scanning = true
        Task.detached {
            let result = Scanner.scan(category: .browser, minSize: 1)
            await MainActor.run { scanned = true; items = result.items; scanning = false }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("扫描历史", "Scan History")).font(.title2).bold()
                    Text(tr("记录保存在本机应用支持目录，不上传。", "History stays on this Mac.")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                    HistoryStore.shared.clear()
                    state.history = []
                } label: { Label(tr("清空历史", "Clear History"), systemImage: "trash") }
                .disabled(state.history.isEmpty)
            }
            .padding(18)
            Divider()
            if state.history.isEmpty {
                EmptyStateView(icon: "clock.arrow.circlepath", title: tr("暂无记录", "No history yet"),
                               message: tr("完成一次扫描或清理后，这里会留下记录。", "Completed scans and cleanups will appear here."))
            } else {
                List(state.history) { record in
                    HStack(spacing: 12) {
                        Image(systemName: icon(for: record.kind)).foregroundStyle(Brand.primary).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(displayName(record.kind)) · \(record.detail)").lineLimit(1)
                            Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if record.bytes > 0 {
                            Text(formatBytes(record.bytes)).bold().monospacedDigit()
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .onAppear { state.history = HistoryStore.shared.load() }
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "扫描": return "magnifyingglass"
        case "清理": return "trash"
        case "卸载": return "app.badge"
        case "维护": return "wrench.and.screwdriver"
        default: return "clock"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("notifyOnFinish") private var notifyOnFinish = true
    @AppStorage("menuBarMonitor") private var menuBarMonitor = true

    var body: some View {
        @Bindable var language = AppLanguage.shared
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                CleanerArtwork.mark.resizable().frame(width: 60,height: 60)
                Text("Cleaner").font(.title.bold())
                Spacer()
                Text(tr("设置", "Settings")).foregroundStyle(.secondary)
            }
            GroupBox {
              VStack(spacing: 12) {
                Picker(tr("语言", "Language"), selection: $language.choice) {
                    Text(tr("跟随系统", "System")).tag("system")
                    Text("简体中文").tag("zh-Hans")
                    Text("English").tag("en")
                }.pickerStyle(.segmented).frame(maxWidth: .infinity)
                Picker(tr("主题", "Appearance"), selection: $appearance) {
                    Text(tr("跟随系统", "System")).tag("system")
                    Text(tr("浅色", "Light")).tag("light")
                    Text(tr("深色", "Dark")).tag("dark")
                }
                .pickerStyle(.segmented).frame(maxWidth: .infinity)
              }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            GroupBox {
              VStack(alignment: .leading, spacing: 12) {
                Toggle(tr("扫描/清理完成时发送通知", "Notify me after scans and cleanups"), isOn: $notifyOnFinish)
                    .onChange(of: notifyOnFinish) { _, on in if on { Notify.requestIfNeeded() } }
                Toggle(tr("菜单栏显示监控入口", "Show monitor in menu bar"), isOn: $menuBarMonitor)
                HStack {
                    Text(tr("后台助手", "Background helper"))
                    Spacer()
                    Text(displayName(state.agentStatus)).foregroundStyle(.secondary)
                    Button(state.agentStatus == "已启用" ? tr("停用", "Disable") : tr("启用", "Enable")) { state.toggleAgent() }
                }
              }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            GroupBox {
              VStack(alignment: .leading, spacing: 8) {
                LabeledContent(tr("应用", "App"), value: "Cleaner")
                LabeledContent(tr("版本", "Version"), value: Brand.version)
                LabeledContent(tr("开发者", "Developer"), value: "Yohal")
                LabeledContent(tr("版权", "Copyright"), value: "© 2026 Yohal")
                Text(tr("完全离线运行，不依赖第三方账号、订阅或激活服务器，不收集任何数据。", "Works offline without accounts, subscriptions or activation servers. No data is collected."))
                    .font(.caption).foregroundStyle(.secondary)
              }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
        }
        .tint(Brand.primary)
        .padding(24).frame(width: 540)
        .background(Brand.panel(scheme)).background(Brand.sky)
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        .onAppear { state.refreshAgentStatus() }
    }
}

struct MenuBarView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "sparkles").foregroundStyle(Brand.primary)
                Text("Cleaner").bold()
                Spacer()
                Text(Brand.version).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            row(icon: "cpu", label: "CPU", value: "\(Int(state.snapshot.cpuUsage * 100))%")
            row(icon: "memorychip", label: tr("内存", "Memory"),
                value: "\(formatBytes(state.snapshot.memoryUsed)) / \(formatBytes(state.snapshot.memoryTotal))")
            row(icon: "internaldrive", label: tr("磁盘可用", "Free space"), value: formatBytes(state.snapshot.disk.free))
            row(icon: "arrow.down.circle", label: tr("下载", "Download"),
                value: "\(formatBytes(Int64(state.snapshot.netInPerSec)))/s")
            row(icon: "arrow.up.circle", label: tr("上传", "Upload"),
                value: "\(formatBytes(Int64(state.snapshot.netOutPerSec)))/s")
            Divider()
            Button(tr("打开主窗口", "Open Main Window")) {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button(tr("智能扫描", "Smart Scan")) {
                NSApp.activate(ignoringOtherApps: true)
                state.section = .smart
                state.runSmartScan()
            }
            Button(tr("退出", "Quit")) { NSApp.terminate(nil) }
        }
        .padding(14)
        .frame(width: 260)
        .background(Brand.panel(scheme)).background(Brand.sky)
    }

    private func row(icon: String, label: String, value: String) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(Brand.primary).frame(width: 20)
            Text(label)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}
