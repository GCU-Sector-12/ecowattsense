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

    static let page = Color(light: 0xF5F7FA, dark: 0x0B1210)
    static let card = Color(light: 0xFFFFFF, dark: 0x131D19)
    static let track = Color(light: 0xD8DCDD, dark: 0x2A3832)
    static let border = Color(light: 0xE6E9ED, dark: 0x22302A)

    static let text = Color(light: 0x142B26, dark: 0xE6EEEA)
    static let muted = Color(light: 0x728095, dark: 0x8A9A93)

    static let chartLine = Color(light: 0x189B2D, dark: 0x3DBE55)
    static let chartFill = Color(light: 0xECF9ED, dark: 0x1A3324)
    static let chartGrid = Color(light: 0xE6E9ED, dark: 0x22302A)

    /// The card of the window: radius 16, padding 22, gap 14 (the Windows client).
    static let radius: CGFloat = 16
    static let cardPadding: CGFloat = 22
    static let spacing: CGFloat = 14

    // MARK: - The window of the energy suite (same look as the Windows client)

    /// The sidebar, its selected item and its small text. White is the text on the dark sidebar in both modes.
    static let sidebarText = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let sidebar = Color(light: 0x123C32, dark: 0x0C2621)
    static let sidebarSelected = Color(light: 0x285E50, dark: 0x1F4A3F)
    static let sidebarSubtitle = Color(light: 0xC1D8CF, dark: 0x8FB3A6)

    /// The tinted cards: Monitoring (green) and Last report (amber).
    static let cardGreen = Color(light: 0xE5F5E8, dark: 0x173328)
    static let cardAmber = Color(light: 0xFFF5DC, dark: 0x3A3117)
    /// Small notes on a card. The amber card has its own, so the text stays readable on it.
    static let note = Color(light: 0x52685D, dark: 0x8A9A93)
    static let noteOnAmber = Color(light: 0x746746, dark: 0xD9C99A)
    /// Nothing around a card in light mode. In dark mode a thin line keeps the card apart from the page.
    static let cardEdge = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark ? NSColor(hex: 0x22302A) : NSColor.clear
    })

    /// The dot of the Monitoring card.
    static let dotRunning = Color(light: 0x3FA34D, dark: 0x3FA34D)
    static let dotStopped = Color(light: 0xB8C0CC, dark: 0x5B6670)

    /// The 24 hour chart and the donut. The three state colors are only for Active, Idle and Unused.
    static let historyLine = Color(light: 0x285E50, dark: 0x35886F)
    static let batteryBand = Color(light: 0xFBE3CC, dark: 0x4A3524)
    static let historyGrid = Color(light: 0xE3E8EE, dark: 0x24302B)
    static let stateActive = Color(light: 0x3FA34D, dark: 0x3FA34D)
    static let stateIdle = Color(light: 0xE5B53B, dark: 0xE5B53B)
    static let stateUnused = Color(light: 0xB8C0CC, dark: 0x5B6670)
    static let emptyRing = Color(light: 0xE3E8EE, dark: 0x24302B)

    /// The names the Settings page of the window uses. Same values as page, text, muted and note.
    static let suitePage = page
    static let suiteText = text
    static let suiteMuted = muted
    static let suiteNote = note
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
