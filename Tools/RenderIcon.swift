// From the project root: swift Tools/RenderIcon.swift
// Exports the canonical approved Cleaner radar mark to both macOS icon sets.
import AppKit

func renderIcons() throws {
        let source = URL(fileURLWithPath: "App/Assets.xcassets/CleanerMark.imageset/cleaner-mark.png")
        guard let mark = NSBitmapImageRep(data: try Data(contentsOf: source)),
              mark.pixelsWide == 1024, mark.pixelsHigh == 1024, mark.hasAlpha else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(size)x\(size)"
                let resolution = String(size * scale)
                let appAsset = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/\(name)@\(scale)x.png")
                let standalone = URL(fileURLWithPath: "App/AppIcon.iconset/\(name)\(scale == 2 ? "@2x" : "").png")
                let resizer = Process()
                resizer.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
                resizer.arguments = ["-z", resolution, resolution, source.path, "--out", appAsset.path]
                resizer.standardOutput = FileHandle.nullDevice
                try resizer.run()
                resizer.waitUntilExit()
                guard resizer.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
                try Data(contentsOf: appAsset).write(to: standalone, options: .atomic)
            }
        }
}

try renderIcons()
