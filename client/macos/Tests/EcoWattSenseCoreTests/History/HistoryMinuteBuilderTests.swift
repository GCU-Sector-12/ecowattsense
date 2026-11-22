import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of the minute builder: samples go in, one row comes out when a UTC minute is over.
// A sample describes the time since the sample before it (the power is an average over that time).

/// Feeds the samples one by one and gives all rows that came out, in order.
private func feed(_ builder: inout HistoryMinuteBuilder, _ samples: [Sample]) -> [HistoryRow] {
    var rows: [HistoryRow] = []
    for sample in samples {
        rows += builder.add(sample)
    }
    return rows
}

@Test func aFullMinuteGivesOneRowAtTheEndOfTheMinute() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", device: 99),
        historySample("2026-11-14T10:00:10Z", device: 10),
        historySample("2026-11-14T10:00:30Z", device: 20),
        historySample("2026-11-14T10:00:50Z", device: 30),
        historySample("2026-11-14T10:01:05Z", device: 40),
    ])

    let row = try #require(rows.first)
    #expect(rows.count == 1)
    #expect(row.endUTC == historyTime("2026-11-14T10:01:00Z"))
    #expect(row.seconds == 60)
    // Weights 10, 20, 20 and 10 seconds: (100 + 400 + 600 + 400) / 60.
    #expect(row.deviceW == 25.0)
    #expect(row.measuredW == 25.0)
    #expect(row.level == "L1")
    #expect(row.onBattery == false)
}

@Test func noRowComesOutBeforeTheMinuteIsOver() {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10),
        historySample("2026-11-14T10:00:30Z", device: 10),
        historySample("2026-11-14T10:00:59Z", device: 10),
    ])

    #expect(rows.isEmpty)
}

@Test func theFirstMinuteIsShortWhenTheAppStartsInTheMiddleOfAMinute() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:40Z", device: 10),
        historySample("2026-11-14T10:00:50Z", device: 10),
        historySample("2026-11-14T10:01:10Z", device: 10),
    ])

    let row = try #require(rows.first)
    #expect(rows.count == 1)
    #expect(row.endUTC == historyTime("2026-11-14T10:01:00Z"))
    #expect(row.seconds == 20)
}

@Test func aSampleOnTheBoundaryClosesTheMinuteBeforeIt() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:30Z", device: 10),
        historySample("2026-11-14T10:01:00Z", device: 10),
    ])

    let row = try #require(rows.first)
    #expect(row.endUTC == historyTime("2026-11-14T10:01:00Z"))
    #expect(row.seconds == 30)
}

@Test func theMinuteThatCrossesMidnightEndsAtMidnight() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T23:59:30Z", device: 10),
        historySample("2026-11-15T00:00:20Z", device: 10),
    ])

    let row = try #require(rows.first)
    #expect(row.endUTC == historyTime("2026-11-15T00:00:00Z"))
    #expect(row.seconds == 30)
}

@Test func aSlowSampleThatCoversSeveralMinutesGivesOneRowForEach() {
    var builder = HistoryMinuteBuilder()
    // Exactly 3 minutes after the last sample is not a gap ("more than 3 minutes" is).
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:30Z", device: 10),
        historySample("2026-11-14T10:03:30Z", device: 10),
    ])

    #expect(rows.map(\.seconds) == [30, 60, 60])
    #expect(rows.map(\.endUTC) == [
        historyTime("2026-11-14T10:01:00Z"), historyTime("2026-11-14T10:02:00Z"), historyTime("2026-11-14T10:03:00Z"),
    ])
}

@Test func aSampleMoreThanThreeMinutesLaterIsAGapAndTheGapGetsNoRow() throws {
    var builder = HistoryMinuteBuilder()
    let before = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10),
        historySample("2026-11-14T10:00:40Z", device: 10),
    ])
    let atGap = builder.add(historySample("2026-11-14T10:05:00Z", device: 10))
    let after = feed(&builder, [
        historySample("2026-11-14T10:05:20Z", device: 10),
        historySample("2026-11-14T10:06:05Z", device: 10),
    ])

    #expect(before.isEmpty)
    // The open minute is closed at the last good sample, 10:00:40, and it covers 30 seconds.
    let closed = try #require(atGap.first)
    #expect(atGap.count == 1)
    #expect(closed.endUTC == historyTime("2026-11-14T10:00:40Z"))
    #expect(closed.seconds == 30)
    // The new minute starts at the sample after the gap; nothing is made up for the gap.
    let next = try #require(after.first)
    #expect(after.count == 1)
    #expect(next.endUTC == historyTime("2026-11-14T10:06:00Z"))
    #expect(next.seconds == 60)
}

@Test func theClockGoingBackIsAGapToo() throws {
    var builder = HistoryMinuteBuilder()
    _ = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10),
        historySample("2026-11-14T10:00:40Z", device: 10),
    ])
    let atJump = builder.add(historySample("2026-11-14T10:00:20Z", device: 10))
    let after = feed(&builder, [
        historySample("2026-11-14T10:00:50Z", device: 10),
        historySample("2026-11-14T10:01:10Z", device: 10),
    ])

    let closed = try #require(atJump.first)
    #expect(closed.endUTC == historyTime("2026-11-14T10:00:40Z"))
    #expect(closed.seconds == 30)
    let next = try #require(after.first)
    #expect(next.endUTC == historyTime("2026-11-14T10:01:00Z"))
    #expect(next.seconds == 40)
}

@Test func aChangeOfPowerSourceInsideAMinuteClosesTheMinute() throws {
    var builder = HistoryMinuteBuilder()
    _ = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10, onBattery: false),
        historySample("2026-11-14T10:00:30Z", device: 10, onBattery: false),
    ])
    let atChange = builder.add(historySample("2026-11-14T10:00:40Z", device: 5, onBattery: true))
    let after = feed(&builder, [
        historySample("2026-11-14T10:00:50Z", device: 5, onBattery: true),
        historySample("2026-11-14T10:01:10Z", device: 5, onBattery: true),
    ])

    let onMains = try #require(atChange.first)
    #expect(onMains.onBattery == false)
    #expect(onMains.endUTC == historyTime("2026-11-14T10:00:30Z"))
    #expect(onMains.seconds == 20)
    let onBattery = try #require(after.first)
    #expect(onBattery.onBattery)
    #expect(onBattery.endUTC == historyTime("2026-11-14T10:01:00Z"))
    #expect(onBattery.seconds == 20)
    #expect(onBattery.deviceW == 5.0)
}

@Test func aMacWithoutAWholeMacReadingGivesTheChipPowerAndLevelL4() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", chip: 3),
        historySample("2026-11-14T10:00:30Z", chip: 2),
        historySample("2026-11-14T10:01:00Z", chip: 4),
    ])

    let row = try #require(rows.first)
    #expect(row.deviceW == nil)
    #expect(row.measuredW == 3.0)
    #expect(row.level == "L4")
}

@Test func aMinuteWithNoPowerAtAllHasNoLevelAndEmptyPowers() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z"),
        historySample("2026-11-14T10:00:30Z"),
        historySample("2026-11-14T10:01:00Z"),
    ])

    let row = try #require(rows.first)
    #expect(row.deviceW == nil)
    #expect(row.measuredW == nil)
    #expect(row.batteryW == nil)
    #expect(row.level == nil)
}

@Test func theWholeMacPowerWinsOverTheChipPowerAndMeasuredIsTheSameValue() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", device: 12, chip: 3),
        historySample("2026-11-14T10:01:00Z", device: 12, chip: 3),
    ])

    let row = try #require(rows.first)
    #expect(row.deviceW == 12.0)
    #expect(row.measuredW == 12.0)
}

@Test func theBatteryPowerIsAveragedAndKeepsItsSign() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", device: 8, battery: -8, onBattery: true),
        historySample("2026-11-14T10:00:30Z", device: 8, battery: -6, onBattery: true),
        historySample("2026-11-14T10:01:00Z", device: 8, battery: -10, onBattery: true),
    ])

    let row = try #require(rows.first)
    #expect(row.batteryW == -8.0)
    #expect(row.onBattery)
}

@Test func theStateAndTheIdleSecondsAreThoseOfTheLastSampleAndTheProcessorIsAveraged() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", state: .active, idle: 1, cpu: 10),
        historySample("2026-11-14T10:00:20Z", state: .active, idle: 2, cpu: 10),
        historySample("2026-11-14T10:00:50Z", state: .idle, idle: 130, cpu: 40),
        historySample("2026-11-14T10:01:00Z", state: .idle, idle: 140, cpu: 40),
    ])

    let row = try #require(rows.first)
    // The last sample in the minute is the one at 10:01:00, which also belongs to the minute that just ended.
    #expect(row.state == .idle)
    #expect(row.idleSeconds == 140)
    // Weights 20, 30 and 10 seconds: (200 + 1200 + 400) / 60.
    #expect(row.cpuPercent == 30.0)
}

@Test func numbersThatCannotBeRightAreUnknown() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", device: -5, chip: .nan, battery: 99999, cpu: 250),
        historySample("2026-11-14T10:01:00Z", device: -5, chip: .infinity, battery: 99999, cpu: 250),
    ])

    let row = try #require(rows.first)
    #expect(row.deviceW == nil)
    #expect(row.measuredW == nil)
    #expect(row.batteryW == nil)
    #expect(row.cpuPercent == nil)
    #expect(row.level == nil)
}

@Test func aMinuteShorterThanOneSecondGivesNoRow() {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        Sample(time: historyTime("2026-11-14T10:00:59Z", plus: 0.7), deviceWatts: 10),
        Sample(time: historyTime("2026-11-14T10:01:10Z"), deviceWatts: 10),
    ])

    #expect(rows.isEmpty)
}

@Test func twoSamplesAtTheSameTimeAreHarmless() {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10),
        historySample("2026-11-14T10:00:10Z", device: 20),
        historySample("2026-11-14T10:00:20Z", device: 10),
    ])

    #expect(rows.isEmpty)
}

@Test func closeGivesTheOpenMinuteAtTheLastSampleAndThenTheBuilderIsEmpty() throws {
    var builder = HistoryMinuteBuilder()
    _ = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10),
        historySample("2026-11-14T10:00:40Z", device: 10),
    ])

    let rows = builder.close()
    let again = builder.close()

    let row = try #require(rows.first)
    #expect(rows.count == 1)
    #expect(row.endUTC == historyTime("2026-11-14T10:00:40Z"))
    #expect(row.seconds == 30)
    #expect(again.isEmpty)
}

@Test func closeOfAnEmptyBuilderGivesNothing() {
    var builder = HistoryMinuteBuilder()

    #expect(builder.close().isEmpty)
}

@Test func theRowsOfTheBuilderAreAcceptedByTheReaderParser() throws {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:00Z", device: 10.123456, battery: -3.3333, onBattery: true, cpu: 12.34),
        historySample("2026-11-14T10:01:05Z", device: 10.123456, battery: -3.3333, onBattery: true, cpu: 12.34),
    ])

    let line = HistoryRowFormat.line(for: try #require(rows.first))

    #expect(HistoryRowFormat.parse(line) != nil)
}

@Test func aSampleWithATimeThatIsNotARealTimeIsIgnored() {
    var builder = HistoryMinuteBuilder()
    let rows = feed(&builder, [
        historySample("2026-11-14T10:00:10Z", device: 10),
        Sample(time: Date(timeIntervalSince1970: .nan), deviceWatts: 10),
        Sample(time: Date(timeIntervalSince1970: -5), deviceWatts: 10),
        Sample(time: Date(timeIntervalSince1970: 1e300), deviceWatts: 10),
        historySample("2026-11-14T10:01:10Z", device: 10),
    ])

    #expect(rows.count == 1)
    #expect(rows.first?.seconds == 50)
}
