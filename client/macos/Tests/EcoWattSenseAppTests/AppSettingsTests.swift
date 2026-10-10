import Foundation
import Testing
@testable import EcoWattSenseApp

/// A throwaway UserDefaults, so tests never touch the real settings.
private func freshDefaults() -> UserDefaults {
    let name = "ecowattsense-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@MainActor @Test func defaultsFollowMacOsAndUseTheTeamPrice() {
    let settings = AppSettings(defaults: freshDefaults())
    #expect(settings.appearance == .system)
    #expect(settings.chartMinutes == 2)
    #expect(settings.pencePerKilowattHour == 25)
}

@MainActor @Test func changesAreSavedAndLoadedAgain() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults)
    settings.appearance = .dark
    settings.chartMinutes = 5
    settings.pencePerKilowattHour = 31.5

    let reloaded = AppSettings(defaults: defaults)
    #expect(reloaded.appearance == .dark)
    #expect(reloaded.chartMinutes == 5)
    #expect(reloaded.pencePerKilowattHour == 31.5)
}

@MainActor @Test func negativePriceBecomesZero() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults)
    settings.pencePerKilowattHour = -4
    #expect(settings.pencePerKilowattHour == 0)
    #expect(AppSettings(defaults: defaults).pencePerKilowattHour == 0)
}

@MainActor @Test func unknownStoredValuesFallBackToDefaults() {
    let defaults = freshDefaults()
    defaults.set("purple", forKey: "appearance")
    defaults.set(7, forKey: "chartMinutes")

    let settings = AppSettings(defaults: defaults)
    #expect(settings.appearance == .system)
    #expect(settings.chartMinutes == 2)
}

@Test func onlySystemFollowsMacOs() {
    #expect(AppearanceChoice.system.nsAppearance == nil)
    #expect(AppearanceChoice.light.nsAppearance != nil)
    #expect(AppearanceChoice.dark.nsAppearance != nil)
}

@MainActor @Test func notANumberPriceBecomesZero() {
    let settings = AppSettings(defaults: freshDefaults())
    settings.pencePerKilowattHour = .nan
    #expect(settings.pencePerKilowattHour == 0)
}

// MARK: - Which lines the chart shows

@MainActor @Test func theChartShowsOnlyTheWholeMacAtFirst() {
    let settings = AppSettings(defaults: freshDefaults())
    #expect(settings.chartSeries == [.wholeMac])
}

@MainActor @Test func theChosenLinesAreSavedAndLoadedAgain() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults)
    settings.setSeries(.wall, visible: true)
    settings.setSeries(.cpu, visible: true)
    settings.setSeries(.wholeMac, visible: false)

    #expect(AppSettings(defaults: defaults).chartSeries == [.wall, .cpu])
}

@MainActor @Test func hidingEveryLineIsRememberedToo() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults)
    settings.setSeries(.wholeMac, visible: false)

    // An empty choice must not fall back to the default.
    #expect(AppSettings(defaults: defaults).chartSeries.isEmpty)
}

@MainActor @Test func unknownLineNamesAreSkipped() {
    let defaults = freshDefaults()
    defaults.set("battery,hologram,rest", forKey: "chartSeries")
    #expect(AppSettings(defaults: defaults).chartSeries == [.battery, .rest])
}

@MainActor @Test func tickingTheSameLineTwiceChangesNothing() {
    let settings = AppSettings(defaults: freshDefaults())
    settings.setSeries(.wall, visible: true)
    settings.setSeries(.wall, visible: true)
    #expect(settings.chartSeries == [.wholeMac, .wall])
}
