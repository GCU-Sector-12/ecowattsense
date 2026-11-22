// Tests of the texts of the read-only Settings page (SuiteSettingsText): one test for each state of
// the server line, the address, the key, sending, the name and the values.
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let utc = TimeZone(identifier: "UTC")!

/// 14 Nov 2026, 14:05 UTC.
private let checked = Date(timeIntervalSince1970: 1_794_665_100)

private func fromServer(version: Int = 7, interval: Int = 300, idle: Int = 600, unused: Int = 3600) -> ServerSettings {
    var settings = ServerSettings.standard
    settings.settingsVersion = version
    settings.reportIntervalSeconds = interval
    settings.idleThresholdSeconds = idle
    settings.unusedThresholdSeconds = unused
    return settings
}

private func text(_ change: (inout SuiteSettingsFacts) -> Void = { _ in }) -> SuiteSettingsText {
    var facts = SuiteSettingsFacts(timeZone: utc)
    change(&facts)
    return SuiteSettingsText(facts)
}

// MARK: - The line under the title

@Test func beforeTheFirstContactTheLineSaysLocalSettings() {
    #expect(text().sourceLine == "Local settings (not read from the server yet)")
}

@Test func afterAContactTheLineSaysVersionAndTime() {
    let line = text { $0.serverSettings = fromServer(); $0.lastCheck = checked }.sourceLine
    #expect(line == "Settings from the server, version 7, checked 14:05")
}

@Test func settingsRememberedFromTheServerButNotCheckedYetSayUnknownTime() {
    let line = text { $0.serverSettings = fromServer() }.sourceLine
    #expect(line == "Settings from the server, version 7, checked unknown")
}

// MARK: - Server card

@Test func anEmptyAddressIsNotSet() {
    #expect(text().address == "Not set")
    #expect(text { $0.address = "   " }.address == "Not set")
}

@Test func anAddressIsShownTrimmed() {
    #expect(text { $0.address = " https://ews.example.com " }.address == "https://ews.example.com")
}

@Test func theKeyLinesNeverShowTheKey() {
    #expect(text { $0.key = .set }.key == "Server key is set")
    #expect(text { $0.key = .notSet }.key == "Server key is not set")
}

@Test func aKeyThatCannotBeCheckedIsUnknownNotNotSet() {
    #expect(text { $0.key = .unknown }.key == "unknown")
}

@Test func sendingIsOnOrOff() {
    #expect(text { $0.sendingOn = true }.sending == "On")
    #expect(text { $0.sendingOn = false }.sending == "Off")
}

// MARK: - This computer card

@Test func theComputerNameIsShownOrNotSet() {
    #expect(text().computerName == "Not set")
    #expect(text { $0.deviceName = "  " }.computerName == "Not set")
    #expect(text { $0.deviceName = "Lab 1 PC 03" }.computerName == "Lab 1 PC 03")
}

@Test func theDeviceTypeOfAMacIsLaptop() {
    #expect(text().deviceType == "Laptop")
}

@Test func theThreeValuesAreUnknownBeforeTheFirstContact() {
    let none = text()
    #expect(none.reportInterval == "unknown")
    #expect(none.idleAfter == "unknown")
    #expect(none.unusedAfter == "unknown")
}

@Test func theThreeValuesAreMinutesFromTheServer() {
    let page = text { $0.serverSettings = fromServer(interval: 300, idle: 600, unused: 3600) }
    #expect(page.reportInterval == "5 min")
    #expect(page.idleAfter == "10 min")
    #expect(page.unusedAfter == "60 min")
}

@Test func minutesKeepUpToTwoDecimals() {
    #expect(SuiteSettingsText.minutes(150) == "2.5 min")
    #expect(SuiteSettingsText.minutes(90) == "1.5 min")
    #expect(SuiteSettingsText.minutes(10) == "0.17 min")
    #expect(SuiteSettingsText.minutes(60) == "1 min")
}

@Test func aValueThatIsMissingOrOutOfRangeIsUnknown() {
    #expect(SuiteSettingsText.minutes(nil) == "unknown")
    #expect(SuiteSettingsText.minutes(0) == "unknown")
    #expect(SuiteSettingsText.minutes(-60) == "unknown")
    #expect(SuiteSettingsText.minutes(Int.max) == "unknown")
}

// MARK: - About card

@Test func theClientVersionIsShownOrUnknown() {
    #expect(text { $0.clientVersion = "0.1.0" }.clientVersion == "0.1.0")
    #expect(text { $0.clientVersion = nil }.clientVersion == "unknown")
    #expect(text { $0.clientVersion = "" }.clientVersion == "unknown")
}

@Test func theDataFolderIsThePath() {
    #expect(text { $0.dataFolder = "/Users/x/Library/Application Support/EcoWattSense" }.dataFolder
        == "/Users/x/Library/Application Support/EcoWattSense")
}

// MARK: - From the real models

@MainActor @Test func theFactsComeFromTheSettingsAndTheState() {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    settings.serverURL = "https://ews.example.com"
    settings.sendReports = true
    settings.deviceName = "Lab 1"
    var state = SyncState()
    state.settings = fromServer()
    state.lastSuccess = checked
    let facts = SuiteSettingsFacts.make(
        settings: settings, state: state, key: .set, clientVersion: "0.1.0", dataFolder: "/tmp/x", timeZone: utc
    )
    let page = SuiteSettingsText(facts)
    #expect(page.address == "https://ews.example.com")
    #expect(page.sending == "On")
    #expect(page.computerName == "Lab 1")
    #expect(page.key == "Server key is set")
    #expect(page.sourceLine == "Settings from the server, version 7, checked 14:05")
}
