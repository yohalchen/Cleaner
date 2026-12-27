import XCTest

final class CoreTests: XCTestCase {
    private var sandbox: URL!

    override func setUpWithError() throws {
        sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("YohalCleanerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: sandbox)
    }

    private func write(_ relative: String, bytes: Int, fill: UInt8 = 0x41) throws -> URL {
        let url = sandbox.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(repeating: fill, count: bytes).write(to: url)
        return url
    }

    func testFormatBytes() {
        XCTAssertEqual(formatBytes(512), "512 B")
        XCTAssertEqual(formatBytes(2048), "2.0 KB")
        XCTAssertEqual(formatBytes(5 * 1024 * 1024), "5.0 MB")
    }

    func testFileSizeAndScan() throws {
        _ = try write("Library/Caches/com.example.app/blob.bin", bytes: 300_000)
        _ = try write("Library/Caches/small.tmp", bytes: 10)
        _ = try write("Library/Logs/app.log", bytes: 50_000)
        let roots = ScanRoots(home: sandbox)
        let cache = Scanner.scan(category: .appCache, roots: roots, minSize: 1024)
        XCTAssertEqual(cache.items.count, 1)
        XCTAssertEqual(cache.items.first?.name, "com.example.app")
        XCTAssertGreaterThanOrEqual(cache.totalSize, 300_000)
        let logs = Scanner.scan(category: .logs, roots: roots, minSize: 1024)
        XCTAssertEqual(logs.items.count, 1)
    }

    func testLargeFiles() throws {
        _ = try write("Documents/big.mov", bytes: 2_000_000)
        _ = try write("Documents/small.txt", bytes: 100)
        let files = Scanner.largeFiles(in: [sandbox.appendingPathComponent("Documents")],
                                       minSize: 1_000_000)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.name, "big.mov")
    }

    func testDuplicates() throws {
        _ = try write("Documents/a.bin", bytes: 100_000, fill: 0x42)
        _ = try write("Downloads/b.bin", bytes: 100_000, fill: 0x42)
        _ = try write("Downloads/c.bin", bytes: 100_000, fill: 0x43)
        let groups = Scanner.duplicates(in: [sandbox], minSize: 10_000)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.files.count, 2)
        XCTAssertEqual(groups.first?.wasted, 100_000)
    }

    func testTrashAndShred() throws {
        let victim = try write("Documents/victim.txt", bytes: 4096)
        let outcome = Cleaner.trash(paths: [victim.path], sizes: [victim.path: 4096])
        XCTAssertEqual(outcome.removedPaths.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: victim.path))

        let secret = try write("Documents/secret.txt", bytes: 8192)
        try Cleaner.shred(path: secret.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: secret.path))
    }

    func testHistoryRoundTrip() throws {
        let store = HistoryStore(directory: sandbox)
        store.append(HistoryRecord(date: Date(), kind: "扫描", detail: "测试", bytes: 123))
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.bytes, 123)
        store.clear()
        XCTAssertTrue(store.load().isEmpty)
    }

    func testDiskUsageAndMonitor() {
        let disk = Scanner.diskUsage()
        XCTAssertGreaterThan(disk.total, 0)
        XCTAssertGreaterThan(disk.free, 0)
        let monitor = SystemMonitor()
        _ = monitor.snapshot()
        Thread.sleep(forTimeInterval: 0.3)
        let snap = monitor.snapshot()
        XCTAssertGreaterThan(snap.memoryTotal, 0)
        XCTAssertGreaterThanOrEqual(snap.cpuUsage, 0)
        XCTAssertLessThanOrEqual(snap.cpuUsage, 1)
    }

    func testLoginItemsParsing() throws {
        let plist: [String: Any] = ["Label": "cn.yohal.test", "Program": "/bin/echo"]
        let dir = sandbox.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: dir.appendingPathComponent("cn.yohal.test.plist"))
        let items = AppInventory.loginItems(home: sandbox)
            .filter { $0.scope == "用户" }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.label, "cn.yohal.test")
        XCTAssertEqual(items.first?.program, "/bin/echo")
    }

    func testHiddenComponentCatalogDetection() throws {
        // 在隔离目录里模拟 MAU 式隐藏组件：锚点 .app + 系统文件 + 用户偏好
        let anchor = try write("System/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app/Contents/MacOS/Microsoft AutoUpdate", bytes: 2048)
        let appURL = anchor.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let plist: [String: Any] = ["CFBundleIdentifier": "com.microsoft.autoupdate2",
                                    "CFBundleShortVersionString": "4.86",
                                    "CFBundleName": "Microsoft AutoUpdate"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: appURL.appendingPathComponent("Contents/Info.plist"))
        _ = try write("System/Library/LaunchAgents/com.microsoft.update.agent.plist", bytes: 405)
        _ = try write("Home/Library/Preferences/com.microsoft.autoupdate2.plist", bytes: 1667)
        let sysRoot = sandbox.appendingPathComponent("System")
        let home = sandbox.appendingPathComponent("Home")
        let def = HiddenComponents.Definition(
            name: "Microsoft AutoUpdate", vendor: "Microsoft", detail: "d", impact: "i",
            anchorPath: appURL.path,
            systemPaths: [appURL.deletingLastPathComponent().path,
                          sysRoot.appendingPathComponent("Library/LaunchAgents/com.microsoft.update.agent.plist").path,
                          sysRoot.appendingPathComponent("Library/LaunchDaemons/com.microsoft.autoupdate.helper.plist").path],
            userRelativePaths: ["Library/Preferences/com.microsoft.autoupdate2.plist",
                                "Library/Preferences/com.microsoft.autoupdate.fba.plist"],
            launchLabels: ["com.microsoft.update.agent"])
        let comp = HiddenComponents.component(from: def, home: home)
        XCTAssertTrue(comp != nil)
        XCTAssertEqual(comp?.bundleID, "com.microsoft.autoupdate2")
        XCTAssertEqual(comp?.version, "4.86")
        // 不存在的文件（helper plist、fba 偏好）不列入
        XCTAssertEqual(comp?.systemFiles.count, 2)
        XCTAssertEqual(comp?.userFiles.count, 1)
        XCTAssertGreaterThan(comp?.size ?? 0, 2048)
        // 锚点不存在时不报组件
        let missing = HiddenComponents.Definition(
            name: "X", vendor: "Y", detail: "", impact: "",
            anchorPath: sandbox.appendingPathComponent("nope.app").path,
            systemPaths: [], userRelativePaths: [], launchLabels: [])
        XCTAssertTrue(HiddenComponents.component(from: missing, home: home) == nil)
    }

    func testHiddenComponentDiscoveryAndSafety() throws {
        _ = try write("AppSupport/Vendor/Helper.app/Contents/MacOS/Helper", bytes: 1024)
        let root = sandbox.appendingPathComponent("AppSupport")
        let found = HiddenComponents.detect(home: sandbox, definitions: [],
                                            discoveryRoots: [(root, true)])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.name, "Helper")
        XCTAssertEqual(found.first?.fromCatalog, false)
        XCTAssertEqual(found.first?.systemFiles.count, 1)
        // 安全边界：只允许 /Library 与主目录之下
        XCTAssertTrue(HiddenComponents.isAllowedRemovalPath(
            "/Library/Application Support/Microsoft/MAU2.0", home: sandbox))
        XCTAssertTrue(HiddenComponents.isAllowedRemovalPath(
            sandbox.appendingPathComponent("Library/Preferences/x.plist").path, home: sandbox))
        XCTAssertFalse(HiddenComponents.isAllowedRemovalPath("/Library", home: sandbox))
        XCTAssertFalse(HiddenComponents.isAllowedRemovalPath("/System/Library/Foo", home: sandbox))
        XCTAssertFalse(HiddenComponents.isAllowedRemovalPath("/Applications/Word.app", home: sandbox))
        // 系统删除脚本：含 bootout 与带引号的 rm 路径
        let comp = HiddenComponent(
            name: "Microsoft AutoUpdate", vendor: "Microsoft", bundleID: nil, version: nil,
            detail: "", impact: "", mainPath: "/Library/Application Support/Microsoft/MAU2.0",
            files: [ComponentFile(path: "/Library/Application Support/Microsoft/MAU2.0",
                                  size: 1, isSystem: true),
                    ComponentFile(path: "/Applications/Evil.app", size: 1, isSystem: true)],
            launchLabels: ["com.microsoft.update.agent"], fromCatalog: true)
        let script = HiddenComponents.systemRemovalScript(for: comp, home: sandbox, uid: 501)
        XCTAssertTrue(script?.contains("bootout system/com.microsoft.update.agent") == true)
        XCTAssertTrue(script?.contains("rm -rf '/Library/Application Support/Microsoft/MAU2.0'") == true)
        XCTAssertFalse(script?.contains("Evil") == true)
    }
}

extension CoreTests {
    static var allTests: [(String, (CoreTests) -> () throws -> Void)] {
        [("testFormatBytes", testFormatBytes), ("testFileSizeAndScan", testFileSizeAndScan), ("testLargeFiles", testLargeFiles), ("testDuplicates", testDuplicates), ("testTrashAndShred", testTrashAndShred), ("testHistoryRoundTrip", testHistoryRoundTrip), ("testDiskUsageAndMonitor", testDiskUsageAndMonitor), ("testLoginItemsParsing", testLoginItemsParsing), ("testHiddenComponentCatalogDetection", testHiddenComponentCatalogDetection), ("testHiddenComponentDiscoveryAndSafety", testHiddenComponentDiscoveryAndSafety)]
    }
}
