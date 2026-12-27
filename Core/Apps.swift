import Foundation

public enum AppInventory {
    public static func installedApps(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [InstalledApp] {
        let fm = FileManager.default
        var apps: [InstalledApp] = []
        for dir in [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")] {
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for child in children where child.pathExtension == "app" {
                let plistURL = child.appendingPathComponent("Contents/Info.plist")
                var bundleID: String?; var version: String?; var displayName: String?
                if let data = try? Data(contentsOf: plistURL),
                   let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    bundleID = dict["CFBundleIdentifier"] as? String
                    version = dict["CFBundleShortVersionString"] as? String
                    displayName = (dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String)
                }
                apps.append(InstalledApp(path: child.path,
                                         name: displayName ?? child.deletingPathExtension().lastPathComponent,
                                         bundleID: bundleID, version: version,
                                         size: FileSize.size(of: child)))
            }
        }
        return apps.sorted { $0.size > $1.size }
    }

    /// 查找某应用在用户 Library 中的残留文件（按 Bundle ID 与应用名匹配）
    public static func leftovers(for app: InstalledApp,
                                 home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [ScanItem] {
        let fm = FileManager.default
        let lib = home.appendingPathComponent("Library")
        var candidates: [URL] = []
        let searchDirs = ["Application Support", "Caches", "Preferences", "Containers",
                          "Group Containers", "Logs", "Saved Application State", "LaunchAgents"]
        var needles: [String] = []
        if let bid = app.bundleID { needles.append(bid) }
        needles.append(app.name)
        for sub in searchDirs {
            let dir = lib.appendingPathComponent(sub)
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for child in children {
                let name = child.lastPathComponent
                if needles.contains(where: { name == $0 || name.hasPrefix($0 + ".") || name.contains($0) }) {
                    candidates.append(child)
                }
            }
        }
        // Preferences 中以 bundleID 命名的 plist
        if let bid = app.bundleID {
            let pref = lib.appendingPathComponent("Preferences/\(bid).plist")
            if fm.fileExists(atPath: pref.path), !candidates.contains(pref) { candidates.append(pref) }
        }
        return candidates.map {
            ScanItem(path: $0.path, name: $0.lastPathComponent, category: .appCache,
                     size: FileSize.size(of: $0), modified: FileSize.modified(of: $0))
        }.sorted { $0.size > $1.size }
    }

    // MARK: 登录项 / 后台项目（解析 LaunchAgents / LaunchDaemons plist，只读）

    public static func loginItems(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [LoginItemInfo] {
        var result: [LoginItemInfo] = []
        let locations: [(URL, String)] = [
            (home.appendingPathComponent("Library/LaunchAgents"), "用户"),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), "系统"),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), "后台守护"),
        ]
        let fm = FileManager.default
        for (dir, scope) in locations {
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for child in children where child.pathExtension == "plist" {
                var label = child.deletingPathExtension().lastPathComponent
                var program: String?
                var disabled = false
                if let data = try? Data(contentsOf: child),
                   let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    label = (dict["Label"] as? String) ?? label
                    program = (dict["Program"] as? String)
                        ?? (dict["ProgramArguments"] as? [String])?.first
                    disabled = (dict["Disabled"] as? Bool) ?? false
                }
                result.append(LoginItemInfo(label: label, path: child.path, program: program,
                                            scope: scope, enabled: !disabled))
            }
        }
        return result.sorted { ($0.scope, $0.label) < ($1.scope, $1.label) }
    }
}

// MARK: - 隐藏组件（不在 /Applications 中的可卸载组件）

/// 清单式检测：已知组件用定义表精确列出文件；未知组件通过扫描
/// /Library/Application Support 等位置的 .app 包自动发现，
/// 并按 Bundle ID 关联其 LaunchAgent / LaunchDaemon / 特权助手。
public enum HiddenComponents {

    public struct Definition {
        public let name: String
        public let vendor: String
        public let detail: String
        public let impact: String
        /// 判定组件存在的锚点（.app / .bundle），版本与 Bundle ID 从中读取
        public let anchorPath: String
        /// 系统级文件（绝对路径，需管理员授权删除）
        public let systemPaths: [String]
        /// 用户级文件（相对用户主目录，移入废纸篓）
        public let userRelativePaths: [String]
        /// 卸载前先 bootout 的 launchd 标签
        public let launchLabels: [String]
        public init(name: String, vendor: String, detail: String, impact: String,
                    anchorPath: String, systemPaths: [String],
                    userRelativePaths: [String], launchLabels: [String]) {
            self.name = name; self.vendor = vendor; self.detail = detail
            self.impact = impact; self.anchorPath = anchorPath
            self.systemPaths = systemPaths; self.userRelativePaths = userRelativePaths
            self.launchLabels = launchLabels
        }
    }

    public static let catalog: [Definition] = [
        Definition(
            name: "Microsoft AutoUpdate",
            vendor: "Microsoft",
            detail: "微软 Office 自动更新组件，位于系统 Application Support，不出现在「应用程序」中，负责 Word / Excel / PowerPoint / Outlook 等应用的自动更新检查与安装。",
            impact: "卸载后微软应用将不再自动检查与安装更新，需手动下载更新包，或重装 Office 恢复此组件；不影响已安装的 Office 本身与文档。安装收据（/var/db/receipts）会保留。",
            anchorPath: "/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app",
            systemPaths: [
                "/Library/Application Support/Microsoft/MAU2.0",
                "/Library/LaunchAgents/com.microsoft.update.agent.plist",
                "/Library/LaunchDaemons/com.microsoft.autoupdate.helper.plist",
                "/Library/PrivilegedHelperTools/com.microsoft.autoupdate.helper",
                "/Library/Preferences/com.microsoft.autoupdate2.plist",
            ],
            userRelativePaths: [
                "Library/Preferences/com.microsoft.autoupdate2.plist",
                "Library/Preferences/com.microsoft.autoupdate.fba.plist",
                "Library/Caches/com.microsoft.autoupdate2",
                "Library/Application Support/Microsoft AutoUpdate",
            ],
            launchLabels: ["com.microsoft.update.agent", "com.microsoft.autoupdate.helper"]),
        Definition(
            name: "Google Software Update",
            vendor: "Google",
            detail: "Google 自动更新组件（Keystone），位于 /Library/Google，不出现在「应用程序」中，负责 Chrome 等 Google 应用的自动更新。",
            impact: "卸载后 Chrome 等 Google 应用将不再自动更新，需手动下载新版安装；不影响已安装应用本身。",
            anchorPath: "/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdate.bundle",
            systemPaths: [
                "/Library/Google/GoogleSoftwareUpdate",
                "/Library/LaunchAgents/com.google.keystone.agent.plist",
                "/Library/LaunchDaemons/com.google.keystone.daemon.plist",
                "/Library/PrivilegedHelperTools/com.google.Keystone.Agent",
                "/Library/PrivilegedHelperTools/com.google.Keystone.daemon",
            ],
            userRelativePaths: [
                "Library/Google/GoogleSoftwareUpdate",
                "Library/LaunchAgents/com.google.keystone.agent.plist",
                "Library/Caches/com.google.Keystone",
            ],
            launchLabels: ["com.google.keystone.agent", "com.google.keystone.daemon"]),
    ]

    /// 检测全部隐藏组件：清单定义优先，其后是自动发现的未知组件（按大小降序）。
    public static func detect(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                              definitions: [Definition] = catalog,
                              discoveryRoots: [(URL, Bool)]? = nil) -> [HiddenComponent] {
        var result: [HiddenComponent] = []
        var knownAnchors = Set<String>()
        for def in definitions {
            knownAnchors.insert(def.anchorPath)
            if let comp = component(from: def, home: home) { result.append(comp) }
        }
        let roots = discoveryRoots ?? [
            (URL(fileURLWithPath: "/Library/Application Support"), true),
            (home.appendingPathComponent("Library/Application Support"), false),
        ]
        var discovered: [HiddenComponent] = []
        for (root, isSystem) in roots {
            for app in appBundles(under: root, maxDepth: 3) where !knownAnchors.contains(app.path) {
                if let comp = discoveredComponent(app: app, isSystem: isSystem, home: home) {
                    discovered.append(comp)
                }
            }
        }
        discovered.sort { $0.size > $1.size }
        return result + discovered
    }

    /// 按定义检测单个组件；锚点不存在则返回 nil。只列出实际存在的文件。
    public static func component(from def: Definition, home: URL) -> HiddenComponent? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: def.anchorPath) else { return nil }
        let info = bundleInfo(at: URL(fileURLWithPath: def.anchorPath))
        var files: [ComponentFile] = []
        for path in def.systemPaths where fm.fileExists(atPath: path) {
            files.append(ComponentFile(path: path, size: FileSize.size(of: URL(fileURLWithPath: path)),
                                       isSystem: true))
        }
        for rel in def.userRelativePaths {
            let url = home.appendingPathComponent(rel)
            if fm.fileExists(atPath: url.path) {
                files.append(ComponentFile(path: url.path, size: FileSize.size(of: url),
                                           isSystem: false))
            }
        }
        guard !files.isEmpty else { return nil }
        return HiddenComponent(name: def.name, vendor: def.vendor,
                               bundleID: info.bundleID, version: info.version,
                               detail: def.detail, impact: def.impact,
                               mainPath: def.anchorPath, files: files,
                               launchLabels: def.launchLabels, fromCatalog: true)
    }

    /// 在目录下有限深度查找 .app 包（不深入包内部）。
    static func appBundles(under root: URL, maxDepth: Int) -> [URL] {
        let fm = FileManager.default
        var found: [URL] = []
        func walk(_ dir: URL, _ depth: Int) {
            guard depth <= maxDepth,
                  let children = try? fm.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]) else { return }
            for child in children {
                if child.pathExtension == "app" {
                    found.append(child)
                } else if depth < maxDepth,
                          (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    walk(child, depth + 1)
                }
            }
        }
        walk(root, 1)
        return found
    }

    private static func discoveredComponent(app: URL, isSystem: Bool, home: URL) -> HiddenComponent? {
        let fm = FileManager.default
        let info = bundleInfo(at: app)
        var files = [ComponentFile(path: app.path, size: FileSize.size(of: app), isSystem: isSystem)]
        var labels: [String] = []
        if let bid = info.bundleID {
            // 按 Bundle ID 前缀关联系统启动项与特权助手
            let systemDirs = ["/Library/LaunchAgents", "/Library/LaunchDaemons",
                              "/Library/PrivilegedHelperTools"]
            for dir in systemDirs {
                guard let children = try? fm.contentsOfDirectory(atPath: dir) else { continue }
                for child in children where child == bid || child.hasPrefix(bid + ".") {
                    let path = dir + "/" + child
                    files.append(ComponentFile(path: path,
                                               size: FileSize.size(of: URL(fileURLWithPath: path)),
                                               isSystem: true))
                    if dir != "/Library/PrivilegedHelperTools" {
                        labels.append((child as NSString).deletingPathExtension)
                    }
                }
            }
            let pref = home.appendingPathComponent("Library/Preferences/\(bid).plist")
            if fm.fileExists(atPath: pref.path) {
                files.append(ComponentFile(path: pref.path, size: FileSize.size(of: pref),
                                           isSystem: false))
            }
        }
        let vendor = app.deletingLastPathComponent().lastPathComponent
        return HiddenComponent(
            name: info.name ?? app.deletingPathExtension().lastPathComponent,
            vendor: vendor, bundleID: info.bundleID, version: info.version,
            detail: "位于 \(app.deletingLastPathComponent().path)，未出现在「应用程序」中，属隐藏组件。",
            impact: "卸载将删除该组件及其关联的启动项/助手文件；依赖它的应用可能失去自动更新或后台功能，可通过重装对应应用恢复。",
            mainPath: app.path, files: files, launchLabels: labels, fromCatalog: false)
    }

    static func bundleInfo(at bundle: URL) -> (name: String?, bundleID: String?, version: String?) {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any] else { return (nil, nil, nil) }
        return ((dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String),
                dict["CFBundleIdentifier"] as? String,
                dict["CFBundleShortVersionString"] as? String)
    }

    // MARK: 卸载

    /// 安全边界：只允许删除 /Library 与用户主目录之下的路径，且不得是根目录本身。
    public static func isAllowedRemovalPath(_ path: String, home: URL) -> Bool {
        let standardized = (path as NSString).standardizingPath
        for root in ["/Library", home.path] {
            if standardized.hasPrefix(root + "/") { return true }
        }
        return false
    }

    static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 系统级删除脚本：先 bootout 启动项，再删除文件。仅包含通过安全校验的路径。
    public static func systemRemovalScript(for component: HiddenComponent, home: URL,
                                           uid: UInt32 = UInt32(getuid())) -> String? {
        let paths = component.systemFiles.map(\.path)
            .filter { isAllowedRemovalPath($0, home: home) }
        guard !paths.isEmpty else { return nil }
        var lines: [String] = []
        for label in component.launchLabels {
            lines.append("/bin/launchctl bootout system/\(label) 2>/dev/null")
            lines.append("/bin/launchctl bootout gui/\(uid)/\(label) 2>/dev/null")
        }
        for path in paths {
            lines.append("/bin/rm -rf \(shellQuoted(path))")
        }
        return lines.joined(separator: "; ") + "; true"
    }

    /// 执行卸载：用户级文件移入废纸篓；系统级文件经管理员授权对话框删除。
    /// 调用方必须已向用户列清文件并取得确认。
    public static func uninstall(_ component: HiddenComponent,
                                 home: URL = FileManager.default.homeDirectoryForCurrentUser)
        -> CleanOutcome {
        var outcome = CleanOutcome()
        let userPaths = component.userFiles.map(\.path)
            .filter { isAllowedRemovalPath($0, home: home) }
        if !userPaths.isEmpty {
            let sizes = Dictionary(uniqueKeysWithValues: component.userFiles.map { ($0.path, $0.size) })
            let trashed = Cleaner.trash(paths: userPaths, sizes: sizes)
            outcome.removedPaths += trashed.removedPaths
            outcome.failedPaths += trashed.failedPaths
            outcome.freedBytes += trashed.freedBytes
        }
        if let script = systemRemovalScript(for: component, home: home) {
            let appleScript = "do shell script \""
                + script.replacingOccurrences(of: "\\", with: "\\\\")
                        .replacingOccurrences(of: "\"", with: "\\\"")
                + "\" with administrator privileges"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", appleScript]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            var cancelled = false
            if (try? proc.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                let text = String(data: data, encoding: .utf8) ?? ""
                cancelled = text.contains("User canceled") || text.contains("-128")
            } else {
                cancelled = true
            }
            let fm = FileManager.default
            for file in component.systemFiles {
                if !fm.fileExists(atPath: file.path) {
                    outcome.removedPaths.append(file.path)
                    outcome.freedBytes += file.size
                } else {
                    outcome.failedPaths.append((file.path,
                        cancelled ? "管理员授权已取消" : "删除失败"))
                }
            }
        }
        return outcome
    }
}
