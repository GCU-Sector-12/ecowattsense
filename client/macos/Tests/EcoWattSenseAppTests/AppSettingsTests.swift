import Foundation
import Testing
@testable import EcoWattSenseApp

/// A stand in for the login items of the Mac. Tests must never change the real ones.
@MainActor
final class FakeLoginItem: LoginItem {
    var isEnabled: Bool
    var needsApproval = false
    var failure: Error?
    private(set) var calls: [Bool] = []

    init(enabled: Bool = false) {
        isEnabled = enabled
    }

    func setEnabled(_ enabled: Bool) throws {
        calls.append(enabled)
        if let failure { throw failure }
        isEnabled = enabled
    }
}

@MainActor @Test func defaultsFollowMacOsAndUseTheTeamPrice() {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    #expect(settings.appearance == .system)
    #expect(settings.chartMinutes == 2)
    #expect(settings.pencePerKilowattHour == 25)
}

@MainActor @Test func changesAreSavedAndLoadedAgain() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    settings.appearance = .dark
    settings.chartMinutes = 5
    settings.pencePerKilowattHour = 31.5

    let reloaded = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    #expect(reloaded.appearance == .dark)
    #expect(reloaded.chartMinutes == 5)
    #expect(reloaded.pencePerKilowattHour == 31.5)
}

@MainActor @Test func negativePriceBecomesZero() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    settings.pencePerKilowattHour = -4
    #expect(settings.pencePerKilowattHour == 0)
    #expect(AppSettings(defaults: defaults, loginItem: FakeLoginItem()).pencePerKilowattHour == 0)
}

@MainActor @Test func unknownStoredValuesFallBackToDefaults() {
    let defaults = freshDefaults()
    defaults.set("purple", forKey: "appearance")
    defaults.set(7, forKey: "chartMinutes")

    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    #expect(settings.appearance == .system)
    #expect(settings.chartMinutes == 2)
}

@Test func onlySystemFollowsMacOs() {
    #expect(AppearanceChoice.system.nsAppearance == nil)
    #expect(AppearanceChoice.light.nsAppearance != nil)
    #expect(AppearanceChoice.dark.nsAppearance != nil)
}

@MainActor @Test func notANumberPriceBecomesZero() {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    settings.pencePerKilowattHour = .nan
    #expect(settings.pencePerKilowattHour == 0)
}

// MARK: - Which lines the chart shows

@MainActor @Test func theChartShowsOnlyTheWholeMacAtFirst() {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    #expect(settings.chartSeries == [.wholeMac])
}

@MainActor @Test func theChosenLinesAreSavedAndLoadedAgain() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    settings.setSeries(.wall, visible: true)
    settings.setSeries(.cpu, visible: true)
    settings.setSeries(.wholeMac, visible: false)

    #expect(AppSettings(defaults: defaults, loginItem: FakeLoginItem()).chartSeries == [.wall, .cpu])
}

@MainActor @Test func hidingEveryLineIsRememberedToo() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    settings.setSeries(.wholeMac, visible: false)

    // An empty choice must not fall back to the default.
    #expect(AppSettings(defaults: defaults, loginItem: FakeLoginItem()).chartSeries.isEmpty)
}

@MainActor @Test func unknownLineNamesAreSkipped() {
    let defaults = freshDefaults()
    defaults.set("battery,hologram,rest", forKey: "chartSeries")
    #expect(AppSettings(defaults: defaults, loginItem: FakeLoginItem()).chartSeries == [.battery, .rest])
}

@MainActor @Test func tickingTheSameLineTwiceChangesNothing() {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    settings.setSeries(.wall, visible: true)
    settings.setSeries(.wall, visible: true)
    #expect(settings.chartSeries == [.wholeMac, .wall])
}

// MARK: - Start at login and the menu bar

private struct LoginFailure: LocalizedError {
    var errorDescription: String? { "The login item could not be changed." }
}

@MainActor @Test func startAtLoginStartsFromWhatTheSystemSays() {
    let on = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem(enabled: true))
    let off = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem(enabled: false))
    #expect(on.launchAtLogin)
    #expect(!off.launchAtLogin)
}

@MainActor @Test func turningStartAtLoginOnAndOffAsksTheSystem() {
    let item = FakeLoginItem()
    let settings = AppSettings(defaults: freshDefaults(), loginItem: item)
    settings.setLaunchAtLogin(true)
    #expect(settings.launchAtLogin)
    settings.setLaunchAtLogin(false)
    #expect(!settings.launchAtLogin)
    #expect(item.calls == [true, false])
}

@MainActor @Test func aFailureShowsAMessageAndTheSwitchStaysWhereTheSystemIs() {
    let item = FakeLoginItem()
    item.failure = LoginFailure()
    let settings = AppSettings(defaults: freshDefaults(), loginItem: item)
    settings.setLaunchAtLogin(true)
    #expect(!settings.launchAtLogin)
    #expect(settings.launchAtLoginMessage == "The login item could not be changed.")
}

@MainActor @Test func whenTheSystemWantsApprovalTheUserIsTold() {
    let item = FakeLoginItem()
    item.needsApproval = true
    let settings = AppSettings(defaults: freshDefaults(), loginItem: item)
    settings.setLaunchAtLogin(true)
    #expect(settings.launchAtLoginMessage?.contains("Login Items") == true)
}

@MainActor @Test func aGoodChangeClearsTheOldMessage() {
    let item = FakeLoginItem()
    item.failure = LoginFailure()
    let settings = AppSettings(defaults: freshDefaults(), loginItem: item)
    settings.setLaunchAtLogin(true)
    item.failure = nil
    settings.setLaunchAtLogin(true)
    #expect(settings.launchAtLoginMessage == nil)
}

@MainActor @Test func theMenuBarItemIsOnByDefault() {
    let defaults = freshDefaults()
    #expect(AppSettings(defaults: defaults, loginItem: FakeLoginItem()).showInMenuBar)
    #expect(AppSettings.menuBarEnabled(in: defaults))
}

@MainActor @Test func theMenuBarChoiceIsSavedForTheNextRunAndForTheAppDelegate() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    settings.showInMenuBar = false
    #expect(!AppSettings.menuBarEnabled(in: defaults))
    #expect(!AppSettings(defaults: defaults, loginItem: FakeLoginItem()).showInMenuBar)
}

@MainActor @Test func theDockIconStaysByDefault() {
    let defaults = freshDefaults()
    #expect(!AppSettings(defaults: defaults, loginItem: FakeLoginItem()).hideDockIcon)
    #expect(!AppSettings.hidesDockIcon(in: defaults))
}

@MainActor @Test func hidingTheDockIconIsSavedAndNeedsTheMenuBarItem() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    settings.hideDockIcon = true
    #expect(AppSettings.hidesDockIcon(in: defaults))

    // Without the menu bar item there would be no way back, so the Dock icon is not hidden.
    settings.showInMenuBar = false
    #expect(!AppSettings.hidesDockIcon(in: defaults))
}

// MARK: - Sending reports

@MainActor @Test func nothingIsSentByDefault() {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())

    #expect(!settings.sendReports)
    #expect(settings.serverURL == "")
    #expect(!settings.serverKeySaved)
}

@MainActor @Test func theServerSettingsAreSavedAndLoadedAgain() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())

    settings.sendReports = true
    settings.serverURL = "https://ews.example.com"
    settings.serverKeySaved = true

    let reloaded = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    #expect(reloaded.sendReports)
    #expect(reloaded.serverURL == "https://ews.example.com")
    #expect(reloaded.serverKeySaved)
}

@MainActor @Test func theNameOfThisMacIsEmptyByDefaultAndSaved() {
    let defaults = freshDefaults()
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    #expect(settings.deviceName == "")

    settings.deviceName = "Lab 1 PC 03"

    #expect(AppSettings(defaults: defaults, loginItem: FakeLoginItem()).deviceName == "Lab 1 PC 03")
}
