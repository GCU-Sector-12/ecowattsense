// CardTextsTests.swift: the texts of the cards of the window "This computer", for each state a card can be in.
// The cases follow the Windows tests (Test-HistorySummary.ps1, ViewerText) and the window spec (part B).
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let utc = TimeZone(secondsFromGMT: 0)!
private let plus2 = TimeZone(secondsFromGMT: 7200)!

private func time(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text) ?? Date(timeIntervalSince1970: 0)
}

private func row(_ end: String, watts: Double? = 10, measured: Double? = nil, battery: Bool = false, seconds: Int = 60) -> HistoryRow {
    HistoryRow(
        endUTC: time(end), seconds: seconds, onBattery: battery, state: .active, deviceW: watts, measuredW: measured,
        level: "L1")
}

// MARK: - Small texts

@Test func wattsHaveOneDecimalAndUnknownIsNeverZero() {
    #expect(CardText.watts(12.34) == "12.3 W")
    #expect(CardText.watts(0) == "0.0 W")
    #expect(CardText.watts(nil) == "Unknown")
    #expect(CardText.watts(-1) == "Unknown")
    #expect(CardText.watts(.nan) == "Unknown")
    #expect(CardText.watts(.infinity) == "Unknown")
}

@Test func kilowattHoursHaveTwoDecimalsAndTheMeasuredOnlyNote() {
    #expect(CardText.kwh(0.42) == "0.42 kWh")
    #expect(CardText.kwh(nil) == "Unknown")
    #expect(CardText.kwh(-0.1) == "Unknown")
    #expect(CardText.kwh(0.42, measuredOnly: true) == "0.42 kWh (processor and memory only)")
    #expect(CardText.kwh(nil, measuredOnly: true) == "Unknown")
}

@Test func theShortIdIsTheFirstEightHexCharactersInLowerCase() {
    #expect(CardText.shortID(fileText: "0A1B2C3D-1111-2222-3333-444455556666") == "0a1b2c3d")
    #expect(CardText.shortID(fileText: "  0a1b2c3d9f \n") == "0a1b2c3d")
    #expect(CardText.shortID(fileText: nil) == "Unknown")
    #expect(CardText.shortID(fileText: "") == "Unknown")
    #expect(CardText.shortID(fileText: "0a1b2c3") == "Unknown")
    #expect(CardText.shortID(fileText: "0a1b2c3z") == "Unknown")
}

@Test func theDeviceIdIsReadFromTheJsonOfTheDeviceFile() {
    let json = Data(#"{"device_id":"0A1B2C3D-1111-2222-3333-444455556666"}"#.utf8)
    #expect(CardText.deviceID(fromJSON: json) == "0A1B2C3D-1111-2222-3333-444455556666")
    #expect(CardText.deviceID(fromJSON: nil) == nil)
    #expect(CardText.deviceID(fromJSON: Data("not json".utf8)) == nil)
    #expect(CardText.deviceID(fromJSON: Data(#"{"device_id":42}"#.utf8)) == nil)
    #expect(CardText.deviceID(fromJSON: Data(#"["device_id"]"#.utf8)) == nil)
}

@Test func timesAreShownInTheGivenZoneWithEnglishMonths() {
    let moment = time("2026-11-14T10:05:00Z")
    #expect(CardText.clock(moment, timeZone: utc) == "10:05")
    #expect(CardText.clock(moment, timeZone: plus2) == "12:05")
    #expect(CardText.dayAndClock(moment, timeZone: utc) == "14 Nov 10:05")
    #expect(CardText.dayAndClock(moment, timeZone: plus2) == "14 Nov 12:05")
    #expect(CardText.dayAndClock(time("2026-11-14T23:30:00Z"), timeZone: plus2) == "15 Nov 01:30")
}

// MARK: - Monitoring

@Test func monitoringSaysMeasuringWhenTheWholeMacIsRead() {
    let text = MonitoringText.make(isDemo: false, hasWholeMac: true, rows: [], timeZone: utc)
    #expect(text.word == "Measuring")
    #expect(text.isRunning)
}

@Test func monitoringSaysNotMeasuringBeforeTheFirstReading() {
    let text = MonitoringText.make(isDemo: false, hasWholeMac: false, rows: [], timeZone: utc)
    #expect(text.word == "Not measuring")
    #expect(!text.isRunning)
}

@Test func monitoringSaysDemoDataInDemoMode() {
    let text = MonitoringText.make(isDemo: true, hasWholeMac: true, rows: [], timeZone: utc)
    #expect(text.word == "Demo data")
    #expect(!text.isRunning)
}

@Test func theLastMeasurementIsTheTimeOfTheNewestRow() {
    let rows = [row("2026-11-14T10:05:00Z"), row("2026-11-14T10:03:00Z")]
    let text = MonitoringText.make(isDemo: false, hasWholeMac: true, rows: rows, timeZone: plus2)
    #expect(text.lastMeasurement == "Last measurement 12:05")
}

@Test func theLastMeasurementIsUnknownWithoutRows() {
    let text = MonitoringText.make(isDemo: false, hasWholeMac: true, rows: [], timeZone: utc)
    #expect(text.lastMeasurement == "Last measurement unknown")
}

// MARK: - Level

@Test func levelOneWhenTheWholeMacIsRead() {
    let text = LevelText.make(hasWholeMac: true, hasOtherReading: true)
    #expect(text == LevelText(value: "L1", line: "Whole computer measured"))
}

@Test func levelFourWhenOnlyThePartsAreKnown() {
    let text = LevelText.make(hasWholeMac: false, hasOtherReading: true)
    #expect(text == LevelText(value: "L4", line: "Not measured; the server estimates"))
}

@Test func levelIsUnknownBeforeTheFirstReading() {
    let text = LevelText.make(hasWholeMac: false, hasOtherReading: false)
    #expect(text == LevelText(value: "Unknown", line: "No level reported yet"))
}

// MARK: - Power

private let now = time("2026-11-14T12:00:00Z")
private let noLive = LiveReading()

@Test func powerIsUnknownWithNoRowsAndNoLiveReading() {
    let text = PowerText.make(rows: [], now: now, timeZone: utc, live: noLive)
    #expect(text == PowerText(value: "Unknown", note: "", today: "Unknown", source: "Unknown"))
}

@Test func powerComesFromTheNewestFreshRow() {
    let rows = [row("2026-11-14T11:59:00Z", watts: 12.34, battery: true)]
    let text = PowerText.make(rows: rows, now: now, timeZone: utc, live: LiveReading(wholeMacWatts: 99, onBattery: false))
    #expect(text.value == "12.3 W")
    #expect(text.source == "Battery")
    #expect(text.note == "")
}

@Test func powerBeforeTheFirstRowIsTheLiveWholeMacValue() {
    let live = LiveReading(wholeMacWatts: 8.04, onBattery: false)
    let text = PowerText.make(rows: [], now: now, timeZone: utc, live: live)
    #expect(text.value == "8.0 W")
    #expect(text.source == "Mains")
    #expect(text.note == "")
}

@Test func aStaleRowIsNotShownAsThePowerNow() {
    let rows = [row("2026-11-14T11:56:00Z", watts: 50)]
    let live = LiveReading(wholeMacWatts: 8, onBattery: true)
    let text = PowerText.make(rows: rows, now: now, timeZone: utc, live: live)
    #expect(text.value == "8.0 W")
    #expect(text.source == "Battery")
}

@Test func onlyTheChipPowerGivesTheProcessorAndMemoryNote() {
    let live = LiveReading(chipWatts: 3)
    let text = PowerText.make(rows: [], now: now, timeZone: utc, live: live)
    #expect(text.value == "3.0 W")
    #expect(text.note == "Processor and memory only.")
    #expect(text.source == "Unknown")
}

@Test func aRowWithOnlyTheMeasuredPartGivesTheNoteAndTheTodayNote() {
    let rows = [row("2026-11-14T11:59:00Z", watts: nil, measured: 4, seconds: 3600)]
    let text = PowerText.make(rows: rows, now: now, timeZone: utc, live: noLive)
    #expect(text.value == "4.0 W")
    #expect(text.note == "Processor and memory only.")
    #expect(text.today == "0.00 kWh (processor and memory only)" || text.today.hasSuffix("(processor and memory only)"))
}

@Test func todayAddsUpTheRowsOfTheLocalDay() {
    let rows = [
        row("2026-11-14T10:00:00Z", watts: 100, seconds: 3600),
        row("2026-11-14T11:00:00Z", watts: 100, seconds: 3600),
    ]
    let text = PowerText.make(rows: rows, now: now, timeZone: utc, live: noLive)
    #expect(text.today == "0.20 kWh")
}

@Test func todayOnlyCountsTheDayOfNowInTheLocalZone() {
    let rows = [row("2026-11-14T21:30:00Z", watts: 100, seconds: 3600)]
    let late = time("2026-11-14T21:45:00Z")
    #expect(PowerText.make(rows: rows, now: late, timeZone: utc, live: noLive).today == "0.10 kWh")
    // In UTC+2 the row ended on the 14th at 23:30, and now is 23:45: still today.
    #expect(PowerText.make(rows: rows, now: late, timeZone: plus2, live: noLive).today == "0.10 kWh")
    // A row of the day before does not count.
    let before = [row("2026-11-13T21:30:00Z", watts: 100, seconds: 3600)]
    #expect(PowerText.make(rows: before, now: late, timeZone: utc, live: noLive).today == "Unknown")
}

@Test func aFailedHistoryReadGivesUnknownNeverZero() {
    // The reader gives no rows when it cannot read a file. No rows must not show as 0 kWh.
    let text = PowerText.make(rows: [], now: now, timeZone: utc, live: LiveReading(wholeMacWatts: 5, onBattery: false))
    #expect(text.today == "Unknown")
    #expect(text.value == "5.0 W")
}

// MARK: - Last report

@Test func lastReportSaysSendingIsOffWhenItIsOff() {
    let text = LastReportText.make(sendingOn: false, lastSuccess: time("2026-11-14T10:05:00Z"), status: .idle, waiting: 4, timeZone: utc)
    #expect(text == LastReportText(value: "Sending is off", note: ""))
}

@Test func lastReportWaitsForTheFirstReport() {
    let none = LastReportText.make(sendingOn: true, lastSuccess: nil, status: .connecting, waiting: 0, timeZone: utc)
    #expect(none == LastReportText(value: "Waiting for the first report", note: "All reports sent."))
    let three = LastReportText.make(sendingOn: true, lastSuccess: nil, status: .connecting, waiting: 3, timeZone: utc)
    #expect(three.note == "Waiting to send: 3 reports")
}

@Test func lastReportShowsTheTimeAndTheResultWord() {
    let at = time("2026-11-14T10:05:00Z")
    func value(_ status: SyncStatus) -> String {
        LastReportText.make(sendingOn: true, lastSuccess: at, status: status, waiting: 0, timeZone: utc).value
    }
    #expect(value(.connected) == "14 Nov 10:05 (ok)")
    #expect(value(.connecting) == "14 Nov 10:05 (ok)")
    #expect(value(.noNetwork) == "14 Nov 10:05 (network)")
    #expect(value(.failing(.unreachable)) == "14 Nov 10:05 (network)")
    #expect(value(.failing(.wrongKey)) == "14 Nov 10:05 (unauthorised)")
    #expect(value(.failing(.rejected)) == "14 Nov 10:05 (rejected)")
    #expect(value(.failing(.serverError(status: 500))) == "14 Nov 10:05 (server_error)")
}
