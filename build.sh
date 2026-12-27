#!/bin/bash
# Cleaner 一键构建：编译 + 单元测试 + 组装 build/Cleaner.app
set -euo pipefail
cd "$(dirname "$0")"
DERIVED="build/DerivedData"
echo "== xcodebuild build =="
xcodebuild -project YohalCleaner.xcodeproj -scheme YohalCleaner \
  -configuration Release -derivedDataPath "$DERIVED" \
  -destination 'platform=macOS,arch=arm64' build
echo "== xcodebuild test =="
xcodebuild -project YohalCleaner.xcodeproj -scheme YohalCleaner \
  -configuration Debug -derivedDataPath "$DERIVED" \
  -destination 'platform=macOS,arch=arm64' test
APP_SRC="$DERIVED/Build/Products/Release/Cleaner.app"
rm -rf build/Cleaner.app
ditto "$APP_SRC" build/Cleaner.app
codesign --verify --deep --strict build/Cleaner.app
echo "构建完成：$(pwd)/build/Cleaner.app"
