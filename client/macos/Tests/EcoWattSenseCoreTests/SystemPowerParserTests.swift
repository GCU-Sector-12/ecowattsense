import Foundation
import Testing
@testable import EcoWattSenseCore

private func fixture(_ name: String) throws -> [String: Any] {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "plist", subdirectory: "Fixtures")
    )
    let data = try Data(contentsOf: url)
    let object = try PropertyListSerialization.propertyList(from: data, format: nil)
    return try #require(object as? [String: Any])
}

// MARK: - Real capture, on battery

@Test func readsWholeMacPowerFromRealCapture() throws {
    let snapshot = try SystemPowerParser.parse(try fixture("battery-discharging-mac16-8"))
    #expect(snapshot.state == .battery)
    #expect(snapshot.systemLoadMilliwatts == 21293)
    #expect(snapshot.batteryPercent == 97)
    #expect(snapshot.minutesRemaining == 207)
}

@Test func batteryPowerIsNegativeWhenDischarging() throws {
    // Stored as 18446744073709526528, which is -25088 as a signed number.
    let snapshot = try SystemPowerParser.parse(try fixture("battery-discharging-mac16-8"))
    #expect(snapshot.batteryMilliwatts == -25088)
}

@Test func onBatteryNothingComesFromTheWall() throws {
    let snapshot = try SystemPowerParser.parse(try fixture("battery-discharging-mac16-8"))
    #expect(snapshot.adapterInputMilliwatts == 0)
    #expect(snapshot.wallEstimateMilliwatts == 0)
    #expect(snapshot.adapterRatedWatts == nil)
}

// MARK: - Built by hand

private func properties(
    connected: Bool,
    charging: Bool,
    load: Int = 20000,
    powerIn: Int = 0,
    loss: Int = 0
) -> [String: Any] {
    [
        "ExternalConnected": connected,
        "IsCharging": charging,
        "CurrentCapacity": 80,
        "TimeRemaining": 65535,
        "AdapterDetails": ["Watts": 96],
        "PowerTelemetryData": [
            "SystemLoad": load, "SystemPowerIn": powerIn, "AdapterEfficiencyLoss": loss,
        ],
        "BatteryData": ["BatteryPower": 5000],
    ]
}

@Test func connectedAndChargingIsCharging() throws {
    let snapshot = try SystemPowerParser.parse(properties(connected: true, charging: true))
    #expect(snapshot.state == .charging)
}

@Test func connectedButNotChargingIsPluggedIn() throws {
    let snapshot = try SystemPowerParser.parse(properties(connected: true, charging: false))
    #expect(snapshot.state == .pluggedIn)
}

@Test func wallEstimateIsAdapterOutputPlusAdapterLoss() throws {
    // The stored loss (250) is in mW / 3.6, so it is 900 mW.
    let snapshot = try SystemPowerParser.parse(
        properties(connected: true, charging: true, powerIn: 30000, loss: 250)
    )
    #expect(snapshot.adapterLossMilliwatts == 900)
    #expect(snapshot.wallEstimateMilliwatts == 30900)
    #expect(snapshot.adapterRatedWatts == 96)
}

@Test func liveReadingsWinOverTheStoredMinuteValues() throws {
    let live = LiveReadings(
        systemWatts: 18.5, adapterWatts: 15, batteryMillivolts: 12500, batteryMilliamps: -1480
    )
    let snapshot = try SystemPowerParser.parse(
        properties(connected: true, charging: true, load: 20000, powerIn: 30000, loss: 250),
        live: live
    )
    #expect(snapshot.systemLoadMilliwatts == 18500)
    #expect(snapshot.adapterInputMilliwatts == 15000)
    #expect(snapshot.batteryMilliwatts == -18500)
    // Same share of loss as in the stored minute: 900 of 30000, so 450 of 15000.
    #expect(snapshot.adapterLossMilliwatts == 450)
}

@Test func withoutLiveReadingsTheStoredValuesAreUsed() throws {
    let snapshot = try SystemPowerParser.parse(properties(connected: true, charging: true, load: 20000), live: nil)
    #expect(snapshot.systemLoadMilliwatts == 20000)
}

@Test func unknownTimeRemainingIsNil() throws {
    let snapshot = try SystemPowerParser.parse(properties(connected: false, charging: false))
    #expect(snapshot.minutesRemaining == nil)
}

@Test func missingTelemetryThrows() {
    #expect(throws: SystemPowerError.missingTelemetry) {
        try SystemPowerParser.parse(["ExternalConnected": true])
    }
}

@Test func unsignedRegistryNumbersBecomeSigned() {
    #expect(SystemPowerParser.number(NSNumber(value: UInt64(18446744073709549619))) == -1997)
    #expect(SystemPowerParser.number(NSNumber(value: 21293)) == 21293)
    #expect(SystemPowerParser.number(true as NSNumber) == nil)
}

// MARK: - Billing

@Test func billableIsWallWhenPluggedInAndLoadOnBattery() {
    let plugged = SystemPowerSnapshot(
        state: .charging, systemLoadMilliwatts: 20000, batteryMilliwatts: 10000,
        adapterInputMilliwatts: 30000, adapterLossMilliwatts: 3000, batteryPercent: 50
    )
    let onBattery = SystemPowerSnapshot(
        state: .battery, systemLoadMilliwatts: 20000, batteryMilliwatts: -23000,
        adapterInputMilliwatts: 0, adapterLossMilliwatts: 0, batteryPercent: 50
    )
    #expect(plugged.billableMilliwatts == 33000)
    #expect(onBattery.billableMilliwatts == 20000)
}

/// Runs on every Mac with a battery. Not a fixed value, only a sanity check.
@Test func realReaderGivesAPlausibleReading() throws {
    let snapshot = try SystemPowerReader().readNext()
    #expect(snapshot.systemLoadMilliwatts > 0)
    #expect((0...100).contains(snapshot.batteryPercent))
}

/// The SMC answers on every Mac. Not a fixed value, only a sanity check.
@Test func smcGivesALivePowerNumber() throws {
    let smc = try SMCReader()
    let watts = try #require(smc.float("PSTR"))
    #expect(watts > 0)
    #expect(watts < 400)
}

// MARK: - Real capture, charging (96 W adapter)

@Test func readsTheRealChargingCapture() throws {
    let snapshot = try SystemPowerParser.parse(try fixture("battery-charging-mac16-8"))
    #expect(snapshot.state == .charging)
    #expect(snapshot.batteryPercent == 95)
    #expect(snapshot.adapterRatedWatts == 94)
    #expect(snapshot.systemLoadMilliwatts == 14459)
    #expect(snapshot.adapterInputMilliwatts == 41244)
    #expect(snapshot.batteryMilliwatts == 26828)
}

@Test func theWallEstimateMatchesTheControllersOwnWallEnergyEstimate() throws {
    // The capture has WallEnergyEstimate = 12560, which is 45216 mW (x 3.6).
    let snapshot = try SystemPowerParser.parse(try fixture("battery-charging-mac16-8"))
    #expect(abs(snapshot.wallEstimateMilliwatts - 12560 * 3.6) < 5)
}

@Test func theCaptureObeysSystemEqualsAdapterMinusBattery() throws {
    // Adapter input = what the Mac uses + what goes into the battery.
    let snapshot = try SystemPowerParser.parse(try fixture("battery-charging-mac16-8"))
    let balance = snapshot.adapterInputMilliwatts - snapshot.batteryMilliwatts
    #expect(abs(balance - snapshot.systemLoadMilliwatts) < 50)
}

@Test func whileChargingTheTimeIsTimeToFullNotTimeLeft() throws {
    let snapshot = try SystemPowerParser.parse(try fixture("battery-charging-mac16-8"))
    #expect(snapshot.minutesToFull == 29)
    #expect(snapshot.minutesRemaining == nil)
}

@Test func onBatteryTheTimeIsTimeLeftNotTimeToFull() throws {
    let snapshot = try SystemPowerParser.parse(try fixture("battery-discharging-mac16-8"))
    #expect(snapshot.minutesRemaining == 207)
    #expect(snapshot.minutesToFull == nil)
}
