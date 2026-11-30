import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of the summary: power now, energy today and the energy by state. The rules are those of the Windows
// HistorySummary.cs and DonutGeometry.cs. No data means "unknown" (nil), never 0 kWh.

private let now = historyTime("2026-11-14T10:00:00Z")
private let utc = TimeZone(secondsFromGMT: 0) ?? .current

private func row(
    _ end: String, seconds: Int = 60, device: Double? = nil, measured: Double? = nil, state: ActivityState? = .active
) -> HistoryRow {
    HistoryRow(endUTC: historyTime(end), seconds: seconds, onBattery: false, state: state, deviceW: device, measuredW: measured)
}

// MARK: - Power now

@Test func powerNowIsTheWholeMacPowerOfTheNewestRowWhatEverTheOrder() {
    let rows = [row("2026-11-14T09:59:00Z", device: 7), row("2026-11-14T09:58:00Z", device: 3)]

    #expect(HistorySummary.powerNow(rows: rows, now: now) == PowerReading(watts: 7, measuredOnly: false))
}

@Test func powerNowIsTheMeasuredPartWhenThereIsNoWholeMacValue() {
    let rows = [row("2026-11-14T09:59:00Z", measured: 2.5)]

    #expect(HistorySummary.powerNow(rows: rows, now: now) == PowerReading(watts: 2.5, measuredOnly: true))
}

@Test func powerNowIsUnknownWithNoRowAStaleRowOrNoValue() {
    let stale = [row("2026-11-14T09:56:59Z", device: 7)]
    let empty = [row("2026-11-14T09:59:00Z")]
    let unknown = PowerReading(watts: nil, measuredOnly: false)

    #expect(HistorySummary.powerNow(rows: [], now: now) == unknown)
    #expect(HistorySummary.powerNow(rows: stale, now: now) == unknown)
    #expect(HistorySummary.powerNow(rows: empty, now: now) == unknown)
}

@Test func aRowThatEndedJustUnderThreeMinutesAgoIsStillFresh() {
    let rows = [row("2026-11-14T09:57:01Z", device: 7)]

    #expect(HistorySummary.powerNow(rows: rows, now: now).watts == 7)
}

// MARK: - Energy today

@Test func energyTodayAddsWattsTimesSecondsOfTheRowsOfToday() {
    // 60 W for 60 s is 3600 Ws, that is 0.001 kWh. Two such rows today, one yesterday that does not count.
    let rows = [
        row("2026-11-14T08:00:00Z", device: 60),
        row("2026-11-14T09:00:00Z", device: 60),
        row("2026-11-13T23:59:00Z", device: 60),
    ]

    let today = HistorySummary.energyToday(rows: rows, now: now, timeZone: utc)

    #expect(today.kwh == 0.002)
    #expect(today.includesMeasuredOnly == false)
}

@Test func aRowWithNoWholeMacValueCountsWithTheMeasuredPartAndSaysSo() {
    let rows = [row("2026-11-14T08:00:00Z", device: 60), row("2026-11-14T09:00:00Z", measured: 60)]

    let today = HistorySummary.energyToday(rows: rows, now: now, timeZone: utc)

    #expect(today.kwh == 0.002)
    #expect(today.includesMeasuredOnly)
}

@Test func energyTodayIsUnknownNotZeroWhenNoRowHasAValue() {
    let rows = [row("2026-11-14T08:00:00Z"), row("2026-11-13T08:00:00Z", device: 60)]

    #expect(HistorySummary.energyToday(rows: rows, now: now, timeZone: utc) == TodayEnergy(kwh: nil, includesMeasuredOnly: false))
    #expect(HistorySummary.energyToday(rows: [], now: now, timeZone: utc).kwh == nil)
}

@Test func theDayIsTheDayOfTheGivenTimeZone() {
    // 22:30 UTC on the 14th is 00:30 on the 15th two hours east. A row of 21:00 UTC (23:00 there) is yesterday there.
    let late = historyTime("2026-11-14T22:30:00Z")
    let east = TimeZone(secondsFromGMT: 2 * 3600) ?? utc
    let rows = [row("2026-11-14T21:00:00Z", device: 60), row("2026-11-14T22:10:00Z", device: 60)]

    #expect(HistorySummary.energyToday(rows: rows, now: late, timeZone: east).kwh == 0.001)
    #expect(HistorySummary.energyToday(rows: rows, now: late, timeZone: utc).kwh == 0.002)
}

@Test func aValueThatCannotBeRightIsLeftOutOfTheEnergy() {
    let rows = [row("2026-11-14T08:00:00Z", device: .nan), row("2026-11-14T09:00:00Z", device: -5), row("2026-11-14T09:30:00Z", device: 60)]

    #expect(HistorySummary.energyToday(rows: rows, now: now, timeZone: utc).kwh == 0.001)
}

// MARK: - Energy by state

@Test func theEnergyByStateGivesKwhAndPercentInTheOrderActiveIdleUnused() {
    // 60 W for 3600 s is 0.06 kWh; 30 W for 3600 s is 0.03 kWh.
    let rows = [
        row("2026-11-14T08:00:00Z", seconds: 3600, device: 60, state: .active),
        row("2026-11-14T09:00:00Z", seconds: 3600, device: 30, state: .idle),
    ]

    let result = HistorySummary.energyByState(rows: rows, now: now)

    #expect(result.hasData)
    #expect(result.slices.map(\.state) == [.active, .idle, .unused])
    #expect(abs(result.totalKwh - 0.09) < 1e-12)
    #expect(abs(result.slices[0].kwh - 0.06) < 1e-12)
    #expect(abs(result.slices[1].kwh - 0.03) < 1e-12)
    #expect(result.slices[2].kwh == 0)
    #expect(abs(result.slices[0].percent - 200.0 / 3.0) < 1e-9)
    #expect(abs(result.slices[1].percent - 100.0 / 3.0) < 1e-9)
    #expect(result.slices[2].percent == 0)
    #expect(abs(result.slices.map(\.percent).reduce(0, +) - 100) < 1e-9)
}

@Test func rowsWithNoWholeMacValueNoStateOrOlderThan24HoursAreLeftOutOfTheStates() {
    let rows = [
        row("2026-11-14T08:00:00Z", seconds: 3600, measured: 60, state: .active),
        row("2026-11-14T08:00:00Z", seconds: 3600, device: 60, state: nil),
        row("2026-11-13T10:00:00Z", seconds: 3600, device: 60, state: .active),
        row("2026-11-14T09:00:00Z", seconds: 3600, device: 10, state: .unused),
    ]

    let result = HistorySummary.energyByState(rows: rows, now: now)

    #expect(result.slices[0].kwh == 0)
    #expect(abs(result.totalKwh - 0.01) < 1e-12)
    #expect(abs(result.slices[2].percent - 100) < 1e-9)
}

@Test func theStatesHaveNoDataWhenNothingCountsAndThenAllPercentsAreZero() {
    let none = HistorySummary.energyByState(rows: [], now: now)
    let zero = HistorySummary.energyByState(rows: [row("2026-11-14T09:00:00Z", device: 0)], now: now)

    #expect(none.hasData == false && none.totalKwh == 0)
    #expect(none.slices.map(\.percent) == [0, 0, 0])
    #expect(none.slices.count == 3)
    #expect(zero.hasData == false)
    #expect(zero.slices.map(\.percent) == [0, 0, 0])
}
