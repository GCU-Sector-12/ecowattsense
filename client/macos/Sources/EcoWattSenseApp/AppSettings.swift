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

    private enum Key {
        static let appearance = "appearance"
        static let chartMinutes = "chartMinutes"
        static let chartSeries = "chartSeries"
        static let pencePerKilowattHour = "pencePerKilowattHour"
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

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppearanceChoice(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system

        let minutes = defaults.integer(forKey: Key.chartMinutes)
        chartMinutes = Self.chartMinutesOptions.contains(minutes) ? minutes : Self.defaultChartMinutes

        chartSeries = Self.storedSeries(defaults.string(forKey: Key.chartSeries))

        let price = defaults.object(forKey: Key.pencePerKilowattHour) as? Double
        pencePerKilowattHour = max(0, price ?? Self.defaultPencePerKilowattHour)

        applyAppearance()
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
