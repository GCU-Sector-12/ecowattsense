import AppKit
import SwiftUI

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Match macOS"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// nil means "follow macOS", so dark mode on the Mac gives a dark app.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// User settings. Saved in UserDefaults, so they stay between runs.
@MainActor
final class AppSettings: ObservableObject {
    static let chartMinutesOptions = [1, 2, 5]
    static let defaultChartMinutes = 2
    static let defaultPencePerKilowattHour = 25.0

    /// Shown until the user picks something else.
    static let defaultChartSeries: Set<ChartSeries> = [.wholeMac]
    /// The app lives in the menu bar too, and closing the window does not quit it.
    static let defaultShowInMenuBar = true
    /// Off, because a full menu bar can hide our item (a MacBook with a notch does that).
    /// With the Dock icon gone as well there would be no way back to the window.
    static let defaultHideDockIcon = false
    /// Stop reading CPU, GPU and memory while nobody looks at the window.
    static let defaultPauseWhenHidden = true
    /// Off until the user turns it on and gives an address and a key. Nothing leaves the Mac before that.
    static let defaultSendReports = false

    private enum Key {
        static let appearance = "appearance"
        static let chartMinutes = "chartMinutes"
        static let chartSeries = "chartSeries"
        static let showInMenuBar = "showInMenuBar"
        static let hideDockIcon = "hideDockIcon"
        static let pauseWhenHidden = "pauseWhenHidden"
        static let pencePerKilowattHour = "pencePerKilowattHour"
        static let sendReports = "sendReports"
        static let serverURL = "serverURL"
        static let serverKeySaved = "serverKeySaved"
        static let deviceName = "deviceName"
    }

    @Published var appearance: AppearanceChoice {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            applyAppearance()
        }
    }

    @Published var chartMinutes: Int {
        didSet { defaults.set(chartMinutes, forKey: Key.chartMinutes) }
    }

    /// Which lines the chart shows. Saved as one text, so "nothing" can be saved too.
    @Published var chartSeries: Set<ChartSeries> {
        didSet {
            let names = chartSeries.map(\.rawValue).sorted()
            defaults.set(names.joined(separator: ","), forKey: Key.chartSeries)
        }
    }

    @Published var pencePerKilowattHour: Double {
        didSet {
            // Saves the fixed value first. With @Published the assignment below
            // runs this observer again, which then finds nothing left to fix.
            let price = pencePerKilowattHour.isFinite ? max(0, pencePerKilowattHour) : 0
            defaults.set(price, forKey: Key.pencePerKilowattHour)
            guard price == pencePerKilowattHour else {
                pencePerKilowattHour = price
                return
            }
        }
    }

    /// With it on, the menu bar shows the power and closing the window only hides the app.
    @Published var showInMenuBar: Bool {
        didSet { defaults.set(showInMenuBar, forKey: Key.showInMenuBar) }
    }

    @Published var pauseWhenHidden: Bool {
        didSet { defaults.set(pauseWhenHidden, forKey: Key.pauseWhenHidden) }
    }

    /// Needs the menu bar item. The Dock icon goes away while the window is closed.
    @Published var hideDockIcon: Bool {
        didSet { defaults.set(hideDockIcon, forKey: Key.hideDockIcon) }
    }

    /// Send a report to the team server every few minutes.
    @Published var sendReports: Bool {
        didSet { defaults.set(sendReports, forKey: Key.sendReports) }
    }

    @Published var serverURL: String {
        didSet { defaults.set(serverURL, forKey: Key.serverURL) }
    }

    /// The name the user gives this Mac. Empty means no name. It is only what the user typed:
    /// the network name of the Mac is never read.
    @Published var deviceName: String {
        didSet { defaults.set(deviceName, forKey: Key.deviceName) }
    }

    /// Only a note that a key is in the Keychain, so the screen can say so without reading the key.
    @Published var serverKeySaved: Bool {
        didSet { defaults.set(serverKeySaved, forKey: Key.serverKeySaved) }
    }

    /// The system decides, not us: this is what the login items of the Mac say.
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var launchAtLoginMessage: String?

    private let defaults: UserDefaults
    private let loginItem: LoginItem

    /// For the app delegate, which has no settings object but must know before the window closes.
    static func menuBarEnabled(in defaults: UserDefaults = .standard) -> Bool {
        flag(Key.showInMenuBar, in: defaults, default: defaultShowInMenuBar)
    }

    /// A saved yes or no. `bool(forKey:)` also reads a launch argument like `-key NO`, which
    /// arrives as text. nil in the store means "never set", so the default counts.
    private static func flag(_ key: String, in defaults: UserDefaults, default fallback: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }

    /// True when the Dock icon should go while no window is open.
    static func hidesDockIcon(in defaults: UserDefaults = .standard) -> Bool {
        let wanted = flag(Key.hideDockIcon, in: defaults, default: defaultHideDockIcon)
        return wanted && menuBarEnabled(in: defaults)
    }

    init(defaults: UserDefaults = .standard, loginItem: LoginItem = SystemLoginItem()) {
        self.defaults = defaults
        self.loginItem = loginItem
        launchAtLogin = loginItem.isEnabled
        showInMenuBar = Self.menuBarEnabled(in: defaults)
        hideDockIcon = Self.flag(Key.hideDockIcon, in: defaults, default: Self.defaultHideDockIcon)
        pauseWhenHidden = Self.flag(Key.pauseWhenHidden, in: defaults, default: Self.defaultPauseWhenHidden)
        sendReports = Self.flag(Key.sendReports, in: defaults, default: Self.defaultSendReports)
        serverURL = defaults.string(forKey: Key.serverURL) ?? ""
        deviceName = defaults.string(forKey: Key.deviceName) ?? ""
        serverKeySaved = Self.flag(Key.serverKeySaved, in: defaults, default: false)
        appearance = AppearanceChoice(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system

        let minutes = defaults.integer(forKey: Key.chartMinutes)
        chartMinutes = Self.chartMinutesOptions.contains(minutes) ? minutes : Self.defaultChartMinutes

        chartSeries = Self.storedSeries(defaults.string(forKey: Key.chartSeries))

        let price = defaults.object(forKey: Key.pencePerKilowattHour) as? Double
        pencePerKilowattHour = max(0, price ?? Self.defaultPencePerKilowattHour)

        applyAppearance()
    }

    /// Asks macOS to start the app at login, or to stop doing it. Shows what went wrong.
    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            launchAtLoginMessage = loginItem.needsApproval
                ? "Allow EcoWattSense in System Settings > General > Login Items."
                : nil
        } catch {
            launchAtLoginMessage = error.localizedDescription
        }
        launchAtLogin = loginItem.isEnabled
    }

    /// Shows or hides one line of the chart.
    func setSeries(_ series: ChartSeries, visible: Bool) {
        guard visible else {
            chartSeries.remove(series)
            return
        }
        chartSeries.insert(series)
    }

    /// nil means nothing was saved yet. An empty text means the user hid every line.
    /// Names we do not know any more are skipped.
    private static func storedSeries(_ text: String?) -> Set<ChartSeries> {
        guard let text else { return defaultChartSeries }
        return Set(text.split(separator: ",").compactMap { ChartSeries(rawValue: String($0)) })
    }

    private func applyAppearance() {
        NSApplication.shared.appearance = appearance.nsAppearance
    }
}
