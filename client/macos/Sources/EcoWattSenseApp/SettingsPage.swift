import SwiftUI

/// The pages in the sidebar of the Settings window, like System Settings.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case appearance
    case chart
    case electricity
    case server
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .chart: "Chart"
        case .electricity: "Electricity"
        case .server: "Server"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "circle.lefthalf.filled"
        case .chart: "chart.xyaxis.line"
        case .electricity: "bolt.fill"
        case .server: "icloud.fill"
        case .about: "info.circle.fill"
        }
    }

    /// The color of the little rounded square. Not the green, amber and red of the status
    /// colors: those are only for the Active / Idle / Unused states.
    var color: Color {
        switch self {
        case .general: Color(hex: 0x8E8E93)
        case .appearance: Color(hex: 0x3478F6)
        case .chart: Color(hex: 0x5856D6)
        case .electricity: Color(hex: 0x255E4D)
        case .server: Color(hex: 0x32ADE6)
        case .about: Color(hex: 0x636366)
        }
    }

    /// What the page was last time, as saved text. Unknown text means the first page.
    init(stored: String) {
        self = SettingsPage(rawValue: stored) ?? .general
    }

    /// Where the page is saved in the user defaults.
    static let defaultsKey = "settingsPage"

    /// The page the window opens on: the saved one, or the one a launch flag names
    /// (`-settingsPage server`: the flag stands in front of the saved value for every read).
    static var atLaunch: SettingsPage {
        SettingsPage(stored: UserDefaults.standard.string(forKey: defaultsKey) ?? "")
    }
}
