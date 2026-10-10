import SwiftUI

/// Colors and sizes from docs/design/ui-tokens.json (team decision 2026-10-01).
/// Green, amber and red of the status colors are NOT used here. They are only
/// for the Active / Idle / Unused states.
enum Palette {
    static let sidebar = Color(hex: 0x133931)
    static let accent = Color(hex: 0x255E4D)
    static let leaf = Color(hex: 0x50B54E)

    static let page = Color(hex: 0xF7F9FB)
    static let card = Color.white
    static let track = Color(hex: 0xD8DCDD)
    static let border = Color(hex: 0xE6E9ED)

    static let text = Color(hex: 0x0F172A)
    static let muted = Color(hex: 0x79818E)

    static let chartLine = Color(hex: 0x189B2D)
    static let chartFill = Color(hex: 0xECF9ED)
    static let chartGrid = Color(hex: 0xE6E9ED)

    static let radius: CGFloat = 12
    static let spacing: CGFloat = 16
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
