import AppKit
import SwiftUI

/// Light values come from docs/design/ui-tokens.json (team decision 2026-10-01).
/// Dark values are new for the Mac client. They keep the brand green and are
/// not in the tokens yet. Each color switches by itself with the macOS theme.
///
/// Green, amber and red of the status colors are NOT used here. They are only
/// for the Active / Idle / Unused states.
enum Palette {
    static let header = Color(light: 0x133931, dark: 0x0C2621)
    static let accent = Color(light: 0x255E4D, dark: 0x35886F)
    static let leaf = Color(hex: 0x50B54E)

    static let page = Color(light: 0xF7F9FB, dark: 0x0B1210)
    static let card = Color(light: 0xFFFFFF, dark: 0x131D19)
    static let track = Color(light: 0xD8DCDD, dark: 0x2A3832)
    static let border = Color(light: 0xE6E9ED, dark: 0x22302A)

    static let text = Color(light: 0x0F172A, dark: 0xE6EEEA)
    static let muted = Color(light: 0x79818E, dark: 0x8A9A93)

    static let chartLine = Color(light: 0x189B2D, dark: 0x3DBE55)
    static let chartFill = Color(light: 0xECF9ED, dark: 0x1A3324)
    static let chartGrid = Color(light: 0xE6E9ED, dark: 0x22302A)

    static let suitePage = Color(light: 0xF5F7FA, dark: 0x0B1210)
    static let suiteText = Color(light: 0x142B26, dark: 0xE6EEEA)
    static let suiteMuted = Color(light: 0x728095, dark: 0x8A9A93)
    static let suiteNote = Color(light: 0x52685D, dark: 0x8A9A93)

    static let radius: CGFloat = 12
    static let spacing: CGFloat = 16
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }

    /// Picks `light` or `dark` by the appearance the view is drawn in.
    init(light: UInt32, dark: UInt32) {
        let color = NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
        self.init(nsColor: color)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
