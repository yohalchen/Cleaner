import SwiftUI
import ServiceManagement

enum AppSection: String, CaseIterable, Identifiable {
    case smart = "智能扫描"
    case junk = "系统垃圾"
    case large = "大文件分析"
    case duplicates = "重复文件"
    case disk = "磁盘空间"
    case apps = "卸载"
    case loginItems = "登录项"
    case monitor = "系统监控"
    case maintenance = "系统维护"
    case privacy = "隐私管理"
    case history = "扫描历史"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .smart: return "sparkles"
        case .junk: return "trash"
        case .large: return "doc.on.doc"
        case .duplicates: return "square.on.square"
        case .disk: return "internaldrive"
        case .apps: return "app.badge"
        case .loginItems: return "person.crop.circle.badge.checkmark"
        case .monitor: return "gauge.with.dots.needle.67percent"
        case .maintenance: return "wrench.and.screwdriver"
        case .privacy: return "hand.raised"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var section: AppSection = .smart
    @Published var showAbout = false

    // 智能扫描
    @Published var scanning = false
    @Published var scanPhase = ""
    @Published var results: [CategoryResult] = []
    @Published var lastScanDate: Date?
    @Published var cleaning = false
    @Published var statusMessage = ""

    // 大文件 / 重复
    @Published var largeFiles: [LargeFile] = []
    @Published var largeScanned = false
    @Published var largeScanning = false
    @Published var duplicateGroups: [DuplicateGroup] = []
    @Published var dupScanned = false
    @Published var dupScanning = false

    // 磁盘
    @Published var folderSizes: [(name: String, size: Int64)] = []
    @Published var diskScanning = false

    // 应用
    @Published var installedApps: [InstalledApp] = []
    @Published var hiddenComponents: [HiddenComponent] = []
    @Published var appsLoading = false

    // 登录项
    @Published var loginItems: [LoginItemInfo] = []
    @Published var agentStatus = "未知"

    // 监控
    @Published var snapshot = SystemSnapshot()
    @Published var topProcesses: [SystemMonitor.ProcessInfoRow] = []
    private let monitor = SystemMonitor()
    private var monitorTimer: Timer?

    // 历史
    @Published var history: [HistoryRecord] = []

    init() {
        history = HistoryStore.shared.load()
        startMonitoring()
    }

    var totalJunk: Int64 { results.reduce(0) { $0 + $1.totalSize } }
    var selectedJunk: Int64 {
        results.flatMap(\.items).filter(\.selected).reduce(0) { $0 + $1.size }
    }

    func handle(url: URL) {
        // Cleaner-Yohal://scan?path=/some/dir  或 Cleaner-YohalActions://...
        if url.host == "scan" || url.absoluteString.contains("scan") {
            section = .smart
            runSmartScan()
        }
    }

    // MARK: 智能扫描

    func runSmartScan() {
        guard !scanning else { return }
        scanning = true
        results = []
        statusMessage = ""
        Task.detached(priority: .userInitiated) {
            var collected: [CategoryResult] = []
            for cat in ScanCategory.allCases {
                await MainActor.run { self.scanPhase = tr("正在扫描\(displayName(cat.rawValue))…", "Scanning \(displayName(cat.rawValue))…") }
                collected.append(Scanner.scan(category: cat))
            }
            let completed = collected
            let total = completed.reduce(0) { $0 + $1.totalSize }
            await MainActor.run {
                self.results = completed
                self.scanning = false
                self.scanPhase = ""
                self.lastScanDate = Date()
                HistoryStore.shared.append(HistoryRecord(date: Date(), kind: "扫描",
                    detail: tr("智能扫描发现 \(completed.flatMap(\.items).count) 项", "Smart Scan found \(completed.flatMap(\.items).count) items"), bytes: total))
                self.history = HistoryStore.shared.load()
                if UserDefaults.standard.bool(forKey: "notifyOnFinish") {
                    Notify.send(title: tr("扫描完成", "Scan Complete"), body: tr("发现可清理 \(formatBytes(total))", "\(formatBytes(total)) available to clean"))
                }
            }
        }
    }

    func toggleItem(category: ScanCategory, path: String) {
        guard let ci = results.firstIndex(where: { $0.category == category }),
              let ii = results[ci].items.firstIndex(where: { $0.path == path }) else { return }
        results[ci].items[ii].selected.toggle()
    }

    func setCategorySelected(_ category: ScanCategory, _ value: Bool) {
        guard let ci = results.firstIndex(where: { $0.category == category }) else { return }
        for i in results[ci].items.indices { results[ci].items[i].selected = value }
    }

    func cleanSelected() {
        let items = results.flatMap(\.items).filter(\.selected)
        guard !items.isEmpty, !cleaning else { return }
        cleaning = true
        let sizes = Dictionary(uniqueKeysWithValues: items.map { ($0.path, $0.size) })
        Task.detached(priority: .userInitiated) {
            let outcome = Cleaner.trash(paths: items.map(\.path), sizes: sizes)
            await MainActor.run {
                self.cleaning = false
                let removed = Set(outcome.removedPaths)
                for ci in self.results.indices {
                    self.results[ci].items.removeAll { removed.contains($0.path) }
                }
                self.statusMessage = outcome.failedPaths.isEmpty
                    ? tr("已移入废纸篓 \(outcome.removedPaths.count) 项，共 \(formatBytes(outcome.freedBytes))。清空废纸篓后真正释放空间。", "Moved \(outcome.removedPaths.count) items (\(formatBytes(outcome.freedBytes))) to Trash. Empty Trash to free up space.")
                    : tr("成功 \(outcome.removedPaths.count) 项，失败 \(outcome.failedPaths.count) 项（可能需要完全磁盘访问权限）。", "Moved \(outcome.removedPaths.count) items, \(outcome.failedPaths.count) failed. Full Disk Access may be required.")
                HistoryStore.shared.append(HistoryRecord(date: Date(), kind: "清理",
                    detail: tr("移入废纸篓 \(outcome.removedPaths.count) 项", "Moved \(outcome.removedPaths.count) items to Trash"), bytes: outcome.freedBytes))
                self.history = HistoryStore.shared.load()
                if UserDefaults.standard.bool(forKey: "notifyOnFinish") {
                    Notify.send(title: tr("清理完成", "Cleanup Complete"), body: tr("已处理 \(formatBytes(outcome.freedBytes))", "Processed \(formatBytes(outcome.freedBytes))"))
                }
            }
        }
    }

    // MARK: 大文件 / 重复 / 磁盘

    func scanLargeFiles() {
        guard !largeScanning else { return }
        largeScanning = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dirs = ["Documents", "Downloads", "Desktop", "Movies", "Music", "Pictures"]
            .map { home.appendingPathComponent($0) }
        Task.detached(priority: .userInitiated) {
            let files = Scanner.largeFiles(in: dirs)
            await MainActor.run { self.largeScanned = true; self.largeFiles = files; self.largeScanning = false }
        }
    }

    func scanDuplicates() {
        guard !dupScanning else { return }
        dupScanning = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dirs = ["Documents", "Downloads", "Desktop", "Pictures"]
            .map { home.appendingPathComponent($0) }
        Task.detached(priority: .userInitiated) {
            let groups = Scanner.duplicates(in: dirs)
            await MainActor.run { self.dupScanned = true; self.duplicateGroups = groups; self.dupScanning = false }
        }
    }

    func scanDiskFolders() {
        guard !diskScanning else { return }
        diskScanning = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        Task.detached(priority: .userInitiated) {
            let names = ["Documents", "Downloads", "Desktop", "Movies", "Music", "Pictures", "Library", "Applications"]
            let sizes = Scanner.folderSizes(names.map { home.appendingPathComponent($0) })
            await MainActor.run { self.folderSizes = sizes; self.diskScanning = false }
        }
    }

    // MARK: 应用 / 登录项

    func loadApps() {
        guard !appsLoading else { return }
        appsLoading = true
        Task.detached(priority: .userInitiated) {
            let apps = AppInventory.installedApps()
            let hidden = HiddenComponents.detect()
            await MainActor.run {
                self.installedApps = apps
                self.hiddenComponents = hidden
                self.appsLoading = false
            }
        }
    }

    func loadLoginItems() {
        Task.detached(priority: .userInitiated) {
            let items = AppInventory.loginItems()
            await MainActor.run {
                self.loginItems = items
                self.refreshAgentStatus()
            }
        }
    }

    func refreshAgentStatus() {
        let service = SMAppService.agent(plistName: "cn.yohal.Cleaner.Agent.plist")
        switch service.status {
        case .enabled: agentStatus = "已启用"
        case .notRegistered: agentStatus = "未注册"
        case .requiresApproval: agentStatus = "等待系统批准"
        case .notFound: agentStatus = "未找到（需从 /Applications 运行）"
        @unknown default: agentStatus = "未知"
        }
    }

    func toggleAgent() {
        let service = SMAppService.agent(plistName: "cn.yohal.Cleaner.Agent.plist")
        do {
            if service.status == .enabled { try service.unregister() }
            else { try service.register() }
        } catch {
            statusMessage = tr("助手操作失败：\(error.localizedDescription)", "Helper error: \(error.localizedDescription)")
        }
        refreshAgentStatus()
    }

    // MARK: 监控

    func startMonitoring() {
        monitorTimer?.invalidate()
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.snapshot = self.monitor.snapshot()
            }
        }
        snapshot = monitor.snapshot()
    }

    func refreshProcesses() {
        Task.detached(priority: .utility) {
            let rows = SystemMonitor.topProcesses()
            await MainActor.run { self.topProcesses = rows }
        }
    }
}

// Keep storage identifiers, history kinds and service status independent of display language.
@Observable final class AppLanguage {
    static let shared = AppLanguage()
    var choice = UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "system" {
        didSet { UserDefaults.standard.set(choice, forKey: "interfaceLanguage") }
    }
    var english: Bool {
        choice == "en" || (choice == "system" && Locale.preferredLanguages.first?.hasPrefix("en") == true)
    }
    var locale: Locale { Locale(identifier: english ? "en" : "zh-Hans") }
}

func tr(_ chinese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.shared.english ? english() : chinese()
}

func displayName(_ key: String) -> String {
    guard AppLanguage.shared.english else { return key }
    return englishNames[key] ?? key
}

private let englishNames = [
    "用户":"User", "系统":"System", "后台守护":"Daemons",
    "智能扫描":"Smart Scan", "系统垃圾":"System Junk", "大文件分析":"Large Files",
    "重复文件":"Duplicate Files", "磁盘空间":"Disk Space", "卸载":"Uninstall",
    "登录项":"Login Items", "系统监控":"System Monitor", "系统维护":"Maintenance",
    "隐私管理":"Privacy", "扫描历史":"Scan History", "应用缓存":"App Caches",
    "日志文件":"Logs", "废纸篓":"Trash", "开发残留":"Developer Files", "浏览器缓存":"Browser Cache",
    "已启用":"Enabled", "未注册":"Not registered", "未知":"Unknown", "等待系统批准":"Awaiting approval",
    "未找到（需从 /Applications 运行）":"Run from /Applications", "扫描":"Scan", "清理":"Cleanup", "维护":"Maintenance"
]
