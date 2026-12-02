import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of the text form of one history row. The expected texts are the ones the Windows writer makes
// (client/spike/energy-suite/native/ews-core-tests/src/test_history_status.cpp) and its reader accepts
// (client/windows/EcoWattSense.Client/tests/Test-HistoryReader.ps1).

private let windowsHeader = "v1,ts_utc,seconds,on_battery,state,idle_s,cpu_pct,device_w,measured_w,battery_w,level"

@Test func theHeaderIsTheWindowsHeader() {
    #expect(HistoryRowFormat.header == windowsHeader)
}

@Test func aRowWithAllValuesHasTheWindowsText() {
    // Copied from the Windows test HistoryRowAllValues (test_history_status.cpp line 33).
    let row = HistoryRow(
        endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: true, state: .active, idleSeconds: 45,
        cpuPercent: 12.34, deviceW: 7.5, measuredW: 4.1234, batteryW: -9.87654, level: "L2")

    #expect(HistoryRowFormat.line(for: row) == "v1,2026-11-14T10:05:00Z,60,1,2,45,12.3,7.500,4.123,-9.877,L2")
}

@Test func unknownValuesAreEmptyFields() {
    // Copied from the Windows test HistoryRowUnknownValuesAreEmpty (line 41).
    let row = HistoryRow(endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: false)

    #expect(HistoryRowFormat.line(for: row) == "v1,2026-11-14T10:05:00Z,60,0,,,,,,,")
}

@Test func aNumberThatIsNotFiniteIsAnEmptyField() {
    // Windows test HistoryRowNonFiniteNumberIsEmpty (line 50).
    let row = HistoryRow(
        endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: false, deviceW: .nan, level: "L1")

    #expect(HistoryRowFormat.line(for: row) == "v1,2026-11-14T10:05:00Z,60,0,,,,,,,L1")
}

@Test func theDecimalPointIsADotAndTheDecimalsAreFixed() {
    let row = HistoryRow(
        endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: false, state: .idle, idleSeconds: 7,
        cpuPercent: 5, deviceW: 4.5, measuredW: 0, batteryW: 0)

    #expect(HistoryRowFormat.line(for: row) == "v1,2026-11-14T10:05:00Z,60,0,1,7,5.0,4.500,0.000,0.000,")
}

@Test func aLevelThatIsNotLAndADigitIsWrittenEmpty() {
    let row = HistoryRow(endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: false, level: "LX")

    #expect(HistoryRowFormat.line(for: row).hasSuffix(",,,,,,,"))
}

@Test func theIdleSecondsAreWrittenAsAWholeNumber() {
    let row = HistoryRow(endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: false, idleSeconds: 12.9)

    #expect(HistoryRowFormat.line(for: row) == "v1,2026-11-14T10:05:00Z,60,0,,12,,,,,")
}

@Test func theTimeHasNoFractionOfASecond() {
    let row = HistoryRow(endUTC: historyTime("2026-11-14T10:05:00Z", plus: 0.9), seconds: 60, onBattery: false)

    #expect(HistoryRowFormat.line(for: row).hasPrefix("v1,2026-11-14T10:05:00Z,"))
}

@Test func theWindowsFixtureRowIsRead() throws {
    // The row the Windows reader test makes (Test-HistoryReader.ps1, function Row): cpu 5.0, device 4.5, battery 0.000.
    let row = try #require(HistoryRowFormat.parse(windowsStyleRow("2026-11-14T09:05:00Z")))

    #expect(row.endUTC == historyTime("2026-11-14T09:05:00Z"))
    #expect(row.seconds == 60)
    #expect(row.onBattery == false)
    #expect(row.state == .active)
    #expect(row.idleSeconds == 10)
    #expect(row.cpuPercent == 5.0)
    #expect(row.deviceW == 4.5)
    #expect(row.measuredW == 2.0)
    #expect(row.batteryW == 0)
    #expect(row.level == "L2")
}

@Test func emptyFieldsAreUnknownNotZero() throws {
    // Windows reader test: 'v1,2026-11-14T09:00:00Z,60,1,,,,,,,'.
    let row = try #require(HistoryRowFormat.parse("v1,2026-11-14T09:00:00Z,60,1,,,,,,,"))

    #expect(row.onBattery)
    #expect(row.state == nil)
    #expect(row.idleSeconds == nil)
    #expect(row.cpuPercent == nil)
    #expect(row.deviceW == nil)
    #expect(row.measuredW == nil)
    #expect(row.batteryW == nil)
    #expect(row.level == nil)
}

@Test func aWrittenRowIsReadBackWithTheSameText() throws {
    let row = HistoryRow(
        endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 60, onBattery: true, state: .unused, idleSeconds: 45,
        cpuPercent: 12.3, deviceW: 7.5, measuredW: 4.123, batteryW: -9.877, level: "L1")
    let line = HistoryRowFormat.line(for: row)

    #expect(HistoryRowFormat.parse(line) == row)
}

/// The bad rows of the Windows reader test, each one must be refused.
@Test(arguments: [
    "v1,2026-11-14T09:01:00Z,60,0",
    "v1,yesterday,60,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:02:00Z,60,0,2,10,5.0,99999,2.0,0.000,L2",
    "v1,2026-11-14T09:03:00Z,60,0,7,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:04:00Z,60,2,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:05:00Z,60,0,2,10,5.0,NaN,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,LX",
    "v2,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,0,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,86401,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,-5,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,-1,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,100.1,4.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,-0.5,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,10001,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,0x10,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,inf,2.0,0.000,L2",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,L22",
    "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,L2,extra",
    "v1,2026-02-30T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14T24:00:00Z,60,0,2,10,5.0,4.5,2.0,0.000,L2",
    "v1,2026-11-14 09:06:00,60,0,2,10,5.0,4.5,2.0,0.000,L2",
    "",
])
func aBadRowIsRefused(_ line: String) {
    #expect(HistoryRowFormat.parse(line) == nil)
}

@Test func aRowThatIsTooLongIsRefused() {
    let long = "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,L2" + String(repeating: " ", count: 300)

    #expect(HistoryRowFormat.parse(long) == nil)
}

@Test func aNegativeBatteryPowerIsAllowed() throws {
    let row = try #require(HistoryRowFormat.parse("v1,2026-11-14T09:06:00Z,60,1,2,10,5.0,4.5,2.0,-12.345,L2"))

    #expect(row.batteryW == -12.345)
}

// MARK: - The time text

@Test func theTimeTextIsMadeAndReadAcrossLeapDaysAndYears() {
    let samples = ["1970-01-01T00:00:00Z", "2024-02-29T23:59:59Z", "2026-11-14T10:05:00Z", "2100-03-01T00:00:00Z"]

    for text in samples {
        #expect(HistoryTime.stamp(historyTime(text)) == text)
    }
}

@Test func theTimeTextOfAKnownMomentIsRight() {
    // 1794650700 is ews_test::kTestTime of the Windows tests (test_calc_common.h line 14).
    #expect(HistoryTime.stamp(Date(timeIntervalSince1970: 1_794_650_700)) == "2026-11-14T10:05:00Z")
}

@Test func theDayNameIsTheUTCDate() {
    #expect(HistoryTime.dayName(historyTime("2026-11-14T23:59:59Z")) == "2026-11-14")
    #expect(HistoryTime.dayName(historyTime("2026-11-15T00:00:00Z")) == "2026-11-15")
}

@Test func aFileNameMustBeExactlyADateAndCsv() {
    #expect(HistoryTime.parseDayFileName("2026-11-14.csv") == HistoryTime.dayNumber(historyTime("2026-11-14T12:00:00Z")))
    #expect(HistoryTime.parseDayFileName("2026-02-30.csv") == nil)
    #expect(HistoryTime.parseDayFileName("2026-11-14.csv.bak") == nil)
    #expect(HistoryTime.parseDayFileName("x2026-11-14.csv") == nil)
    #expect(HistoryTime.parseDayFileName("2026-11-14.CSV") == nil)
    #expect(HistoryTime.parseDayFileName("notes.txt") == nil)
}
