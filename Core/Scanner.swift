import Foundation
import CryptoKit

public enum FileSize {
    /// 递归统计文件/目录逻辑大小，跳过符号链接。无权限的条目跳过。
    public static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        // 不跳过包内容：.app 等包本身的大小必须计入（如隐藏组件、应用程序清单）。
        if let en = fm.enumerator(at: url, includingPropertiesForKeys: keys,
                                  options: [],
                                  errorHandler: { _, _ in true }) {
            for case let file as URL in en {
                let v = try? file.resourceValues(forKeys: Set(keys))
                if v?.isSymbolicLink == true { continue }
                if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
            }
        }
        return total
    }

    public static func modified(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}

public struct ScanRoots {
    public var home: URL
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    public func roots(for category: ScanCategory) -> [URL] {
        let lib = home.appendingPathComponent("Library")
        switch category {
        case .appCache:
            return [lib.appendingPathComponent("Caches")]
        case .logs:
            return [lib.appendingPathComponent("Logs")]
        case .trash:
            return [home.appendingPathComponent(".Trash")]
        case .developer:
            return [
                lib.appendingPathComponent("Developer/Xcode/DerivedData"),
                lib.appendingPathComponent("Developer/Xcode/Archives"),
                home.appendingPathComponent(".cache"),
                home.appendingPathComponent(".npm/_cacache"),
            ]
        case .browser:
            return [
                lib.appendingPathComponent("Caches/com.apple.Safari"),
                lib.appendingPathComponent("Caches/Google/Chrome"),
                lib.appendingPathComponent("Caches/Firefox"),
                lib.appendingPathComponent("Safari/LocalStorage"),
            ]
        case .systemJunk:
            return [
                lib.appendingPathComponent("Saved Application State"),
                lib.appendingPathComponent("Containers"), // 仅统计其 Caches 子项，见 scan 特殊处理
            ]
        }
    }
}

public enum Scanner {
    /// 扫描一个分类：列出根目录下一级条目并统计大小，只保留 > 阈值的条目，按大小降序。
    public static func scan(category: ScanCategory, roots: ScanRoots = ScanRoots(),
                            minSize: Int64 = 1024, progress: ((String) -> Void)? = nil) -> CategoryResult {
        let fm = FileManager.default
        var items: [ScanItem] = []
        var seen = Set<String>()
        for root in roots.roots(for: category) {
            progress?(root.path)
            guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                             options: [.skipsHiddenFiles]) else { continue }
            for child in children {
                // Containers 只取每个容器内的 Library/Caches，避免误删应用数据
                var target = child
                if category == .systemJunk && root.lastPathComponent == "Containers" {
                    target = child.appendingPathComponent("Library/Caches")
                    guard fm.fileExists(atPath: target.path) else { continue }
                }
                if seen.contains(target.path) { continue }
                seen.insert(target.path)
                let size = FileSize.size(of: target)
                if size >= minSize {
                    items.append(ScanItem(path: target.path,
                                          name: displayName(for: target, category: category),
                                          category: category, size: size,
                                          modified: FileSize.modified(of: target)))
                }
            }
        }
        items.sort { $0.size > $1.size }
        return CategoryResult(category: category, items: items)
    }

    private static func displayName(for url: URL, category: ScanCategory) -> String {
        if category == .systemJunk && url.lastPathComponent == "Caches" {
            return url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent + " 缓存"
        }
        return url.lastPathComponent
    }

    public static func smartScan(roots: ScanRoots = ScanRoots(),
                                 progress: ((ScanCategory) -> Void)? = nil) -> [CategoryResult] {
        ScanCategory.allCases.map { cat in
            progress?(cat)
            return scan(category: cat, roots: roots)
        }
    }

    // MARK: 大文件 / 旧文件

    public static func largeFiles(in directories: [URL], minSize: Int64 = 100 * 1024 * 1024,
                                  limit: Int = 200, progress: ((Int) -> Void)? = nil) -> [LargeFile] {
        let fm = FileManager.default
        var results: [LargeFile] = []
        var scanned = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey, .isSymbolicLinkKey]
        for dir in directories {
            guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: keys,
                                         options: [.skipsPackageDescendants, .skipsHiddenFiles],
                                         errorHandler: { _, _ in true }) else { continue }
            for case let file as URL in en {
                scanned += 1
                if scanned % 2000 == 0 { progress?(scanned) }
                let v = try? file.resourceValues(forKeys: Set(keys))
                guard v?.isRegularFile == true, v?.isSymbolicLink != true else { continue }
                let size = Int64(v?.fileSize ?? 0)
                if size >= minSize {
                    results.append(LargeFile(path: file.path, size: size, modified: v?.contentModificationDate))
                }
            }
        }
        return Array(results.sorted { $0.size > $1.size }.prefix(limit))
    }

    // MARK: 重复文件（同大小分组 + SHA-256 全文哈希）

    public static func duplicates(in directories: [URL], minSize: Int64 = 1024 * 1024,
                                  progress: ((Int) -> Void)? = nil) -> [DuplicateGroup] {
        let fm = FileManager.default
        var bySize: [Int64: [URL]] = [:]
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        for dir in directories {
            guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: keys,
                                         options: [.skipsPackageDescendants, .skipsHiddenFiles],
                                         errorHandler: { _, _ in true }) else { continue }
            for case let file as URL in en {
                let v = try? file.resourceValues(forKeys: Set(keys))
                guard v?.isRegularFile == true, v?.isSymbolicLink != true else { continue }
                let size = Int64(v?.fileSize ?? 0)
                if size >= minSize { bySize[size, default: []].append(file) }
            }
        }
        var groups: [DuplicateGroup] = []
        var hashed = 0
        for (size, files) in bySize where files.count > 1 {
            var byHash: [String: [String]] = [:]
            for file in files {
                hashed += 1
                if hashed % 20 == 0 { progress?(hashed) }
                if let h = sha256(of: file) { byHash[h, default: []].append(file.path) }
            }
            for (hash, paths) in byHash where paths.count > 1 {
                groups.append(DuplicateGroup(hash: hash, sizeEach: size, files: paths.sorted()))
            }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    public static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = handle.readData(ofLength: 1 << 20)
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: 磁盘空间

    public static func diskUsage(path: String = "/") -> DiskUsage {
        var stat = statfs()
        guard statfs(path, &stat) == 0 else { return DiskUsage(total: 0, free: 0) }
        let total = Int64(stat.f_blocks) * Int64(stat.f_bsize)
        let free = Int64(stat.f_bavail) * Int64(stat.f_bsize)
        return DiskUsage(total: total, free: free)
    }

    /// 统计一组顶层目录占用（用于空间可视化）
    public static func folderSizes(_ urls: [URL]) -> [(name: String, size: Int64)] {
        urls.map { ($0.lastPathComponent, FileSize.size(of: $0)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }
}
