import Foundation

public func formatBytes(_ bytes: Int64) -> String {
    if bytes < 0 { return "—" }
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = Double(bytes)
    var i = 0
    while value >= 1024 && i < units.count - 1 { value /= 1024; i += 1 }
    if i == 0 { return "\(bytes) B" }
    return String(format: value >= 100 ? "%.0f %@" : "%.1f %@", value, units[i])
}

public enum ScanCategory: String, CaseIterable, Codable, Identifiable {
    case appCache = "应用缓存"
    case systemJunk = "系统垃圾"
    case logs = "日志文件"
    case trash = "废纸篓"
    case developer = "开发残留"
    case browser = "浏览器缓存"
    public var id: String { rawValue }
    public var icon: String {
        switch self {
        case .appCache: return "shippingbox"
        case .systemJunk: return "trash.slash"
        case .logs: return "doc.text"
        case .trash: return "trash"
        case .developer: return "hammer"
        case .browser: return "globe"
        }
    }
}

public struct ScanItem: Identifiable, Hashable, Codable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let category: ScanCategory
    public let size: Int64
    public let modified: Date?
    public var selected: Bool = true
    public init(path: String, name: String, category: ScanCategory, size: Int64, modified: Date?) {
        self.path = path; self.name = name; self.category = category
        self.size = size; self.modified = modified
    }
}

public struct CategoryResult: Identifiable {
    public var id: String { category.rawValue }
    public let category: ScanCategory
    public var items: [ScanItem]
    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
}

public struct LargeFile: Identifiable, Hashable {
    public var id: String { path }
    public let path: String
    public let size: Int64
    public let modified: Date?
    public var name: String { (path as NSString).lastPathComponent }
    public var isOld: Bool {
        guard let m = modified else { return false }
        return Date().timeIntervalSince(m) > 180 * 24 * 3600
    }
}

public struct DuplicateGroup: Identifiable {
    public var id: String { hash }
    public let hash: String
    public let sizeEach: Int64
    public var files: [String]
    public var wasted: Int64 { sizeEach * Int64(max(0, files.count - 1)) }
}

public struct InstalledApp: Identifiable, Hashable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleID: String?
    public let version: String?
    public let size: Int64
}

/// 隐藏组件的一个文件：系统级（/Library 等，需管理员授权删除）
/// 或用户级（~/Library 等，移入废纸篓）。
public struct ComponentFile: Identifiable, Hashable {
    public var id: String { path }
    public let path: String
    public let size: Int64
    public let isSystem: Bool
    public init(path: String, size: Int64, isSystem: Bool) {
        self.path = path; self.size = size; self.isSystem = isSystem
    }
}

/// 不在 /Applications 中、用户通常看不到的可卸载组件
/// （如位于 /Library/Application Support 的自动更新组件）。
public struct HiddenComponent: Identifiable, Hashable {
    public var id: String { mainPath }
    public let name: String
    public let vendor: String
    public let bundleID: String?
    public let version: String?
    public let detail: String
    public let impact: String
    public let mainPath: String
    public let files: [ComponentFile]
    public let launchLabels: [String]
    public let fromCatalog: Bool
    public var size: Int64 { files.reduce(0) { $0 + $1.size } }
    public var systemFiles: [ComponentFile] { files.filter(\.isSystem) }
    public var userFiles: [ComponentFile] { files.filter { !$0.isSystem } }
    public init(name: String, vendor: String, bundleID: String?, version: String?,
                detail: String, impact: String, mainPath: String,
                files: [ComponentFile], launchLabels: [String], fromCatalog: Bool) {
        self.name = name; self.vendor = vendor; self.bundleID = bundleID
        self.version = version; self.detail = detail; self.impact = impact
        self.mainPath = mainPath; self.files = files
        self.launchLabels = launchLabels; self.fromCatalog = fromCatalog
    }
}

public struct LoginItemInfo: Identifiable, Hashable {
    public var id: String { path }
    public let label: String
    public let path: String
    public let program: String?
    public let scope: String   // 用户 / 系统
    public let enabled: Bool
}

public struct HistoryRecord: Identifiable, Codable {
    public var id: UUID = UUID()
    public let date: Date
    public let kind: String        // 扫描 / 清理 / 卸载 / 维护
    public let detail: String
    public let bytes: Int64
    public init(date: Date, kind: String, detail: String, bytes: Int64) {
        self.date = date; self.kind = kind; self.detail = detail; self.bytes = bytes
    }
}

public struct DiskUsage {
    public let total: Int64
    public let free: Int64
    public var used: Int64 { total - free }
    public var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}
