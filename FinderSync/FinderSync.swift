import Cocoa
import FinderSync

/// Cleaner Finder 扩展：在访达右键菜单提供「用Cleaner扫描」，
/// 通过 URL Scheme 唤起主应用。扩展本身不读取文件内容、不删除文件。
final class YohalFinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [
            URL(fileURLWithPath: NSHomeDirectory())
        ]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }
        let menu = NSMenu(title: "Cleaner")
        let scan = NSMenuItem(title: "用Cleaner扫描", action: #selector(scanSelected(_:)),
                              keyEquivalent: "")
        scan.target = self
        menu.addItem(scan)
        let open = NSMenuItem(title: "打开Cleaner", action: #selector(openApp(_:)),
                              keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        return menu
    }

    @objc private func scanSelected(_ sender: AnyObject?) {
        let selected = FIFinderSyncController.default().selectedItemURLs() ?? []
        var components = URLComponents()
        components.scheme = "Cleaner-Yohal"
        components.host = "scan"
        if let first = selected.first {
            components.queryItems = [URLQueryItem(name: "path", value: first.path)]
        }
        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openApp(_ sender: AnyObject?) {
        if let url = URL(string: "Cleaner-Yohal://open") {
            NSWorkspace.shared.open(url)
        }
    }
}
