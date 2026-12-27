import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 255)/255, green: Double(hex >> 8 & 255)/255, blue: Double(hex & 255)/255)
    }
}

enum Brand {
    static let primary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.53, green: 0.82, blue: 0.69, alpha: 1)
            : NSColor(srgbRed: 0.07, green: 0.40, blue: 0.32, alpha: 1)
    })
    static let primaryLight = Color(hex: 0x8ac7ae)
    static let accent = Color(hex: 0x4eaa88)
    static let coral = Color.orange
    static let surface = primary.opacity(0.12)
    static let gradient = LinearGradient(colors: [Color(hex: 0x2c8670), Color(hex: 0x124b43)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let iconGradient = gradient
    static var sky: some View { Color(nsColor: .windowBackgroundColor) }
}

enum CleanerArtwork {
    @MainActor static var mark: Image { Image("CleanerMark") }
}

extension Brand {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }
    static func panel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1e2725) : Color(hex: 0xfbfaf6)
    }
}
