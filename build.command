#!/bin/bash
# Cleaner 一键构建：编译 + 单元测试 + 组装 build/Cleaner.app
cd "$(dirname "$0")"
exec > >(tee -a build.log) 2>&1
set -x
trap 'echo BUILD_EXIT=$?; echo done > build-status.txt' EXIT
set -euo pipefail
if [ -f update.tar.gz ]; then tar xzf update.tar.gz && rm -f update.tar.gz; fi
APP="build/Cleaner.app"
APPEX="$APP/Contents/PlugIns/YohalFinderSync.appex"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APPEX/Contents/MacOS" "$APP/Contents/Library/LaunchAgents"
echo "== swiftc app =="
swiftc -O -target arm64-apple-macos14.0 -o "$APP/Contents/MacOS/YohalCleaner" Core/*.swift App/*.swift
echo "== swiftc agent =="
swiftc -O -target arm64-apple-macos14.0 -o "$APP/Contents/MacOS/YohalCleanerAgent" Agent/main.swift
echo "== swiftc findersync =="
swiftc -O -target arm64-apple-macos14.0 -module-name YohalFinderSync -o "$APPEX/Contents/MacOS/YohalFinderSync" FinderSync/FinderSync.swift
sed -e 's/$(EXECUTABLE_NAME)/YohalCleaner/g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/cn.yohal.Cleaner/g' -e 's/$(MACOSX_DEPLOYMENT_TARGET)/14.0/g' App/Info.plist > "$APP/Contents/Info.plist"
sed -e 's/$(EXECUTABLE_NAME)/YohalFinderSync/g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/cn.yohal.Cleaner.FinderSync/g' -e 's/$(PRODUCT_MODULE_NAME)/YohalFinderSync/g' -e 's/$(MACOSX_DEPLOYMENT_TARGET)/14.0/g' FinderSync/Info.plist > "$APPEX/Contents/Info.plist"
cp Agent/cn.yohal.Cleaner.Agent.plist "$APP/Contents/Library/LaunchAgents/"
cp App/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png "$APP/Contents/Resources/AppIcon.png"
if [ -d App/AppIcon.iconset ]; then iconutil -c icns App/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" && echo ICNS_OK; fi
/usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon' "$APP/Contents/Info.plist" || true
echo "== unit tests =="
mkdir -p build/tests
cat > build/tests/shim.swift <<'EOF'
// swiftc 直接编译时 XCTest 断言宏不可用，提供等价断言：失败即终止测试进程。
import Foundation
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, file: StaticString = #file, line: UInt = #line) {
    if a != b { print("XCTAssertEqual failed: \(a) != \(b) at \(file):\(line)"); exit(1) }
}
func XCTAssertTrue(_ v: Bool, file: StaticString = #file, line: UInt = #line) {
    if !v { print("XCTAssertTrue failed at \(file):\(line)"); exit(1) }
}
func XCTAssertFalse(_ v: Bool, file: StaticString = #file, line: UInt = #line) {
    if v { print("XCTAssertFalse failed at \(file):\(line)"); exit(1) }
}
func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T, file: StaticString = #file, line: UInt = #line) {
    if !(a > b) { print("XCTAssertGreaterThan failed: \(a) <= \(b) at \(file):\(line)"); exit(1) }
}
func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: T, _ b: T, file: StaticString = #file, line: UInt = #line) {
    if !(a >= b) { print("XCTAssertGreaterThanOrEqual failed: \(a) < \(b) at \(file):\(line)"); exit(1) }
}
func XCTAssertLessThanOrEqual<T: Comparable>(_ a: T, _ b: T, file: StaticString = #file, line: UInt = #line) {
    if !(a <= b) { print("XCTAssertLessThanOrEqual failed: \(a) > \(b) at \(file):\(line)"); exit(1) }
}
EOF
cat >> build/tests/shim.swift <<'EOF'
class XCTestCase {
    required init() {}
    func setUpWithError() throws {}
    func tearDownWithError() throws {}
}
EOF
sed 's/^import XCTest$/import Foundation/' Tests/CoreTests.swift > build/tests/CoreTests.swift
cat > build/tests/main.swift <<'EOF'
import Foundation
var passed = 0
for (name, test) in CoreTests.allTests {
    let instance = CoreTests()
    do {
        try instance.setUpWithError()
        try test(instance)()
        try instance.tearDownWithError()
        passed += 1
        print("PASS \(name)")
    } catch {
        print("FAIL \(name): \(error)")
        exit(1)
    }
}
print("全部 \(passed) 个单元测试通过")
EOF
swiftc -target arm64-apple-macos14.0 -o build/tests/CoreTests Core/*.swift build/tests/CoreTests.swift build/tests/shim.swift build/tests/main.swift
./build/tests/CoreTests
echo "== codesign =="
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP" && echo CODESIGN_OK
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist"
grep -rli -e macpaw -e cleanmymac -e eney "$APP/Contents/Info.plist" "$APP/Contents/MacOS" || echo NO_PROPRIETARY_STRINGS
find "$APP" -maxdepth 4 | sort
echo "构建完成：$(pwd)/build/Cleaner.app"
echo "== git =="
if [ ! -d .git ]; then git init -q; fi
printf 'build/\n*.log\nbuild-status.txt\n.DS_Store\n' > .gitignore
git add -A
git -c user.name=Yohal -c user.email=7796050@gmail.com commit -q -m "Cleaner 译文蓝美化、浅蓝白底圆环图标、署名位置调整" || echo "无新提交"
git log --oneline -1
echo "== install =="
STAGE="/Applications/Cleaner.app.new-install"
rm -rf "$STAGE"
ditto build/Cleaner.app "$STAGE"
rm -rf /Applications/Cleaner.app
mv "$STAGE" /Applications/Cleaner.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Cleaner.app || true
codesign --verify --deep --strict /Applications/Cleaner.app && echo INSTALL_CODESIGN_OK
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' /Applications/Cleaner.app/Contents/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleName' /Applications/Cleaner.app/Contents/Info.plist
ls /Applications/Cleaner.app/Contents/MacOS
echo "已安装到 /Applications/Cleaner.app"
