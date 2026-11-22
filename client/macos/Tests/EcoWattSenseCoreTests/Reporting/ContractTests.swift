import Foundation
import Testing
@testable import EcoWattSenseCore

/// The files in Fixtures/contract are the examples of the API contract (contract/examples of the
/// API example project). If the server changes the contract, these tests are where it shows.
private func example(_ name: String) throws -> Data {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/contract")
    )
    return try Data(contentsOf: url)
}

private func object(_ data: Data) throws -> NSDictionary {
    try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
}

@Test func aReportIsWrittenExactlyAsTheContractExample() throws {
    let report = try Wire.decoder().decode(Report.self, from: example("report"))
    let written = try Wire.encoder().encode(report)

    #expect(try object(written) == object(example("report")))
}

@Test func theReportExampleMeansWhatWeThinkItMeans() throws {
    let report = try Wire.decoder().decode(Report.self, from: example("report"))

    #expect(report.deviceID == UUID(uuidString: "5f0c1e7a-3b9d-4c1e-8a52-0d6e4f7b9a11"))
    #expect(report.timestamp == Date(timeIntervalSince1970: 1_791_641_100))  // 2026-10-10T14:05:00Z
    #expect(report.intervalSeconds == 300)
    #expect(report.state == .active)
    #expect(report.energyMicrojoules == 5_400_000_000)
}

@Test func aChargingReportIsWrittenExactlyAsTheContractExample() throws {
    let report = try Wire.decoder().decode(Report.self, from: example("report-charging"))
    let written = try Wire.encoder().encode(report)

    #expect(try object(written) == object(example("report-charging")))
}

@Test func theChargingExampleHasTheGridBatteryAndDeviceEnergy() throws {
    let report = try Wire.decoder().decode(Report.self, from: example("report-charging"))

    #expect(report.energyMicrojoules == 6_400_000_000)  // from the grid
    #expect(report.batteryEnergyMicrojoules == 4_260_000_000)
    #expect(report.deviceEnergyMicrojoules == 1_500_000_000)
}

@Test func aReportOnTheBatteryIsWrittenExactlyAsTheContractExample() throws {
    let report = try Wire.decoder().decode(Report.self, from: example("report-battery"))
    let written = try Wire.encoder().encode(report)

    #expect(try object(written) == object(example("report-battery")))
    #expect(report.energyMicrojoules == 0)
    #expect(report.batteryEnergyMicrojoules == -1_800_000_000)
    #expect(report.deviceEnergyMicrojoules == 1_800_000_000)
}

@Test func anOlderReportWithoutTheBatteryFieldsStillReads() throws {
    let report = try Wire.decoder().decode(Report.self, from: example("report"))

    #expect(report.batteryEnergyMicrojoules == nil)
    #expect(report.deviceEnergyMicrojoules == nil)
}

@Test func negativeBatteryEnergyIsWrittenWithItsSign() throws {
    let report = Report(
        deviceID: UUID(), timestamp: Date(timeIntervalSince1970: 1_800_000_000), intervalSeconds: 300,
        state: .active, idleSeconds: 3, cpuPercent: 10, screenLocked: false,
        energyMicrojoules: 0, batteryEnergyMicrojoules: -1_000_000, deviceEnergyMicrojoules: 1_000_000
    )

    let written = try object(Wire.encoder().encode(report))

    #expect(written["battery_energy_uj"] as? Int == -1_000_000)
    #expect(written["device_energy_uj"] as? Int == 1_000_000)
}

@Test func aReportWithoutEnergyHasNoEnergyField() throws {
    let report = makeReport(0, energy: nil)
    let written = try object(Wire.encoder().encode(report))

    #expect(written["energy_uj"] == nil)
    #expect(written["state"] as? Int == 2)
    #expect(written["os"] as? String == "macos")
}

@Test func theDeviceIDIsWrittenInLowerCase() throws {
    let written = try object(Wire.encoder().encode(makeReport(0)))

    #expect(written["device_id"] as? String == "5f0c1e7a-3b9d-4c1e-8a52-0d6e4f7b9a11")
}

@Test func aBatchIsAnArrayOfReports() throws {
    let batch = try Wire.decoder().decode([Report].self, from: example("reports-batch"))
    let written = try Wire.encoder().encode(ReportBatch(reports: batch))

    #expect(batch.count == 2)
    #expect(batch[1].energyMicrojoules == nil)
    let writtenList = try #require(JSONSerialization.jsonObject(with: written) as? NSArray)
    let exampleList = try #require(JSONSerialization.jsonObject(with: example("reports-batch")) as? NSArray)
    #expect(writtenList == exampleList)
}

@Test func readsTheServerSettings() throws {
    let settings = try Wire.decoder().decode(ServerSettings.self, from: example("settings-response"))

    #expect(settings.settingsVersion == 8)
    #expect(settings.reportIntervalSeconds == 300)
    #expect(settings.pingIntervalSeconds == 60)
    #expect(settings.idleThresholdSeconds == 600)
    #expect(settings.unusedThresholdSeconds == 3600)
    #expect(settings.poundsPerKilowattHour == 0.25)
    #expect(settings.pencePerKilowattHour == 25)
    #expect(settings.co2KilogramsPerKilowattHour == 0.2)
    #expect(settings.isFromServer)
}

@Test func settingsThatCarryMoreKeysAreStillRead() throws {
    var json = try #require(JSONSerialization.jsonObject(with: example("settings-response")) as? [String: Any])
    json["alert_threshold_watts"] = 90
    json["something_new"] = ["a": 1]
    let data = try JSONSerialization.data(withJSONObject: json)

    let settings = try Wire.decoder().decode(ServerSettings.self, from: data)

    #expect(settings.settingsVersion == 8)
}

@Test func readsTheResultOfEachReport() throws {
    let answer = try Wire.decoder().decode(ReportsAnswer.self, from: example("reports-result"))

    #expect(answer.results.map(\.status) == [.created, .duplicate, .rejected])
    #expect(answer.results[2].error == "state: Input should be 0, 1 or 2")
}

@Test func readsTheCommandsOfAPing() throws {
    let answer = try Wire.decoder().decode(PingAnswer.self, from: example("ping-response"))

    #expect(answer.settingsVersion == 8)
    #expect(answer.commands.map(\.type) == ["report_now", "set_interval"])
    #expect(answer.commands[1].params["report_interval_seconds"]?.number == 60)
    #expect(answer.registered == true)
}

@Test func anOlderServerThatDoesNotSayIfWeAreRegisteredIsStillRead() throws {
    let json = #"{"settings_version":1,"commands":[]}"#

    let answer = try Wire.decoder().decode(PingAnswer.self, from: Data(json.utf8))

    #expect(answer.registered == nil)
}

@Test func aPingIsWrittenExactlyAsTheContractExample() throws {
    let request = PingRequest(
        deviceID: UUID(uuidString: "5f0c1e7a-3b9d-4c1e-8a52-0d6e4f7b9a11")!,
        unsentReports: 12,
        acks: [CommandAck(commandID: 41, result: .done)]
    )

    #expect(try object(Wire.encoder().encode(request)) == object(example("ping-request")))
}

@Test func aCommandWithParametersWeDoNotKnowIsStillRead() throws {
    let json = #"{"id":1,"type":"future","params":{"a":"text","b":true,"c":null,"d":[1,2],"e":{"x":1},"f":2.5},"expires_at":"2026-10-11T10:30:00.741648Z"}"#

    let command = try Wire.decoder().decode(ServerCommand.self, from: Data(json.utf8))

    #expect(command.params["a"] == .string("text"))
    #expect(command.params["b"] == .bool(true))
    #expect(command.params["c"] == .null)
    #expect(command.params["d"] == .other)
    #expect(command.params["f"]?.number == 2.5)
}

@Test func timesWithAndWithoutMicrosecondsAreBothRead() {
    #expect(Wire.parseDate("2026-10-11T10:30:00Z") == Date(timeIntervalSince1970: 1_791_714_600))
    #expect(Wire.parseDate("2026-10-11T10:30:00.500000Z") == Date(timeIntervalSince1970: 1_791_714_600.5))
    #expect(Wire.parseDate("yesterday") == nil)
}

@Test func onBatteryIsWrittenAsAJSONBoolean() throws {
    let on = try object(Wire.encoder().encode(makeReport(0, onBattery: true)))
    let off = try object(Wire.encoder().encode(makeReport(0)))

    #expect(on["on_battery"] as? Bool == true)
    #expect(off["on_battery"] as? Bool == false)
    #expect((on["on_battery"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } == true)
}

@Test func anOldBufferEntryWithoutOnBatteryStillDecodes() throws {
    let old = """
    {"device_id": "5f0c1e7a-3b9d-4c1e-8a52-0d6e4f7b9a11", "timestamp": "2026-10-10T14:05:00Z",
     "interval_seconds": 300, "state": 2, "idle_seconds": 4, "cpu_percent": 12.5,
     "screen_locked": false, "os": "macos", "device_type": "laptop"}
    """
    let report = try Wire.decoder().decode(Report.self, from: Data(old.utf8))

    #expect(report.onBattery == false)
}

@Test func theReportHasOnlyFieldsTheServerAccepts() throws {
    let accepted: Set<String> = [
        "device_id", "timestamp", "interval_seconds", "state", "idle_seconds", "cpu_percent", "screen_locked",
        "on_battery", "os", "device_type", "energy_uj", "battery_energy_uj", "device_energy_uj", "machine_hash",
    ]
    let report = Report(
        deviceID: UUID(), timestamp: Date(timeIntervalSince1970: 1_800_000_000), intervalSeconds: 300,
        state: .active, idleSeconds: 3, cpuPercent: 10, screenLocked: false, onBattery: true,
        energyMicrojoules: 0, batteryEnergyMicrojoules: -1, deviceEnergyMicrojoules: 1
    )
    let written = try object(Wire.encoder().encode(report))

    #expect(Set(written.allKeys.compactMap { $0 as? String }).isSubset(of: accepted))
}
