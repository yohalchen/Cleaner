import Foundation

public struct CleanOutcome {
    public var removedPaths: [String] = []
    public var failedPaths: [(String, String)] = []
    public var freedBytes: Int64 = 0
}

public enum Cleaner {
    /// 将条目移到废纸篓（默认清理方式，可恢复）。
    public static func trash(paths: [String], sizes: [String: Int64] = [:]) -> CleanOutcome {
        var outcome = CleanOutcome()
        for path in paths {
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                outcome.removedPaths.append(path)
                outcome.freedBytes += sizes[path] ?? 0
            } catch {
                outcome.failedPaths.append((path, error.localizedDescription))
            }
        }
        return outcome
    }

    /// 安全删除（文件粉碎）：先以随机数据覆写再删除。仅对普通文件有效；
    /// 在 SSD/APFS 上覆写不保证物理擦除，界面需如实提示。
    public static func shred(path: String) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            if let en = fm.enumerator(atPath: path) {
                for case let rel as String in en {
                    let full = (path as NSString).appendingPathComponent(rel)
                    var d: ObjCBool = false
                    if fm.fileExists(atPath: full, isDirectory: &d), !d.boolValue {
                        try overwrite(path: full)
                    }
                }
            }
            try fm.removeItem(atPath: path)
        } else {
            try overwrite(path: path)
            try fm.removeItem(atPath: path)
        }
    }

    private static func overwrite(path: String) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0, let handle = FileHandle(forWritingAtPath: path) else { return }
        defer { try? handle.close() }
        var remaining = size
        while remaining > 0 {
            let chunk = Int(min(remaining, 1 << 20))
            var bytes = [UInt8](repeating: 0, count: chunk)
            _ = SecRandomCopyBytes(kSecRandomDefault, chunk, &bytes)
            handle.write(Data(bytes))
            remaining -= Int64(chunk)
        }
        try handle.synchronize()
    }

    /// 清空废纸篓（永久删除 ~/.Trash 内容）。
    public static func emptyTrash(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> CleanOutcome {
        let trash = home.appendingPathComponent(".Trash")
        let fm = FileManager.default
        var outcome = CleanOutcome()
        guard let children = try? fm.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil) else {
            return outcome
        }
        for child in children {
            let size = FileSize.size(of: child)
            do {
                try fm.removeItem(at: child)
                outcome.removedPaths.append(child.path)
                outcome.freedBytes += size
            } catch {
                outcome.failedPaths.append((child.path, error.localizedDescription))
            }
        }
        return outcome
    }
}
