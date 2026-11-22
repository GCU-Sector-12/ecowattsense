// HistoryChartGeometryTests.swift: the geometry of the 24 hour chart (segments, dashed parts, battery bands,
// state band, axis, hour labels) and the frame that scales it. The cases are those of Test-HistoryChart.ps1.
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let utc = TimeZone(secondsFromGMT: 0)!
private let now = Date(timeIntervalSince1970: 1_794_564_030)  // 2026-11-14T10:00:30Z

private func slotTime(_ n: Int) -> Date {
    // Slot 1439 is the minute of `now` (10:00); slot n ends 5 s into its minute.
    Date(timeIntervalSince1970: 1_794_564_000 + Double(n - 1439) * 60 + 5)
}

private func row(_ n: Int, _ watts: Double?, battery: Bool = false, state: ActivityState? = .active) -> HistoryRow {
    HistoryRow(endUTC: slotTime(n), seconds: 60, onBattery: battery, state: state, deviceW: watts, level: "L1")
}

private func measured(_ n: Int, device: Double?, measured: Double?) -> HistoryRow {
    HistoryRow(endUTC: slotTime(n), seconds: 60, onBattery: false, state: .active, deviceW: device, measuredW: measured)
}

private func build(_ rows: [HistoryRow], zone: TimeZone = utc) -> HistoryChartLayout {
    HistoryChartGeometry.build(rows: rows, now: now, timeZone: zone)
}

@Test func noRowsGiveAnEmptyLayoutWithTheDefaultAxis() {
    let layout = build([])
    #expect(layout.segments.isEmpty && layout.batteryRects.isEmpty && layout.stateRects.isEmpty)
    #expect(layout.measuredSegments.isEmpty)
    #expect(layout.axisMax == 10)
}

@Test func theLineBreaksAtAGapAndAtAnEmptyValueAndALoneMinuteIsWidened() {
    let rows = [row(10, 5), row(11, 6), row(12, 7), row(14, 4), row(15, 4.5), row(16, nil), row(18, 3)]
    let layout = build(rows)
    #expect(layout.segments.count == 3)
    #expect(layout.segments[0].count == 3)
    #expect(layout.segments[0][0].x == 10.5)
    #expect(layout.segments[0][2].y == 7)
    #expect(layout.segments[1].count == 2)
    #expect(layout.segments[1][0].x == 14.5)
    #expect(layout.segments[2].count == 2)
    #expect(layout.segments[2][0].x == 18)
    #expect(layout.segments[2][1].x == 19)
}

@Test func batteryRunsBecomeRectangles() {
    let rows = [row(20, 1, battery: true), row(21, 1, battery: true), row(22, 1), row(23, 1, battery: true), row(25, 1, battery: true)]
    let layout = build(rows)
    #expect(layout.batteryRects.count == 3)
    #expect(layout.batteryRects[0] == ChartRect(x: 20, width: 2, state: 1))
    #expect(layout.batteryRects[1] == ChartRect(x: 23, width: 1, state: 1))
    #expect(layout.batteryRects[2].x == 25)
}

@Test func stateRunsJoinAndABreakOrAnUnknownStateSplitsThem() {
    let rows = [
        row(30, 1, state: .active), row(31, 1, state: .active), row(32, 1, state: .idle), row(33, 1, state: nil),
        row(34, 1, state: .unused), row(1438, 1, state: .active), row(1439, 1, state: .active),
    ]
    let layout = build(rows)
    #expect(layout.stateRects.count == 4)
    #expect(layout.stateRects[0] == ChartRect(x: 30, width: 2, state: 2))
    #expect(layout.stateRects[1].state == 1 && layout.stateRects[1].width == 1)
    #expect(layout.stateRects[2].state == 0 && layout.stateRects[2].x == 34)
    #expect(layout.stateRects[3].x == 1438 && layout.stateRects[3].width == 2)
}

@Test func rowsOutsideTheWindowAreDropped() {
    let old = HistoryRow(endUTC: now.addingTimeInterval(-25 * 3600), seconds: 60, onBattery: false, state: .active, deviceW: 99)
    let future = HistoryRow(endUTC: now.addingTimeInterval(120), seconds: 60, onBattery: false, state: .active, deviceW: 99)
    #expect(build([old, future]).segments.isEmpty)
}

@Test func ofTwoRowsInOneSlotTheLaterInTheListWins() {
    let layout = build([row(40, 3), row(40, 8)])
    #expect(layout.segments.count == 1)
    #expect(layout.segments[0][0].y == 8)
}

@Test func theAxisMaximumIsOneTwoFiveOrTenTimesAPowerOfTen() {
    let cases: [(Double, Double)] = [
        (0.3, 0.5), (1, 1), (1.2, 2), (4.7, 5), (5.1, 10), (6.527, 10), (10, 10), (37, 50), (180, 200), (0, 10), (-4, 10),
    ]
    for (input, expected) in cases {
        #expect(HistoryChartGeometry.niceMax(input) == expected, "axis max for \(input)")
    }
    let layout = build([row(5, 6.527)])
    #expect(layout.axisMax == 10)
    #expect(layout.wattTicks == [0, 5, 10])
}

@Test func hourLabelsComeEveryThreeHoursOfLocalTime() {
    func labels(_ zone: TimeZone) -> String {
        build([], zone: zone).hourTicks.map(\.label).joined(separator: " ")
    }
    #expect(labels(utc) == "12:00 15:00 18:00 21:00 00:00 03:00 06:00 09:00")
    #expect(build([]).hourTicks[0].x == 119)
    #expect(labels(TimeZone(secondsFromGMT: 7200)!) == "15:00 18:00 21:00 00:00 03:00 06:00 09:00 12:00")
    #expect(labels(TimeZone(secondsFromGMT: 19_800)!) == "18:00 21:00 00:00 03:00 06:00 09:00 12:00 15:00")
}

@Test func aRowWithOnlyTheMeasuredPartGivesADashedPieceAndTheAxisCoversIt() {
    let rows = [measured(10, device: 5, measured: nil), measured(11, device: nil, measured: 3), measured(12, device: nil, measured: 4),
                measured(13, device: 6, measured: 2), measured(14, device: nil, measured: nil)]
    let layout = build(rows)
    #expect(layout.segments.count == 2)
    #expect(layout.measuredSegments.count == 1)
    #expect(layout.measuredSegments[0].count == 2)
    #expect(layout.measuredSegments[0][1].y == 4)
    #expect(build([measured(11, device: nil, measured: 30)]).axisMax == 50)
    #expect(build([row(10, 5)]).measuredSegments.isEmpty)
}

@Test func theWattLabelsAreShortAndKeepOneDecimalOnlyWhenNeeded() {
    #expect(HistoryChartGeometry.wattLabel(0) == "0 W")
    #expect(HistoryChartGeometry.wattLabel(5) == "5 W")
    #expect(HistoryChartGeometry.wattLabel(10) == "10 W")
    #expect(HistoryChartGeometry.wattLabel(0.25) == "0.25 W")
    #expect(HistoryChartGeometry.wattLabel(100) == "100 W")
}

// MARK: - The frame

@Test func theFrameKeepsTheWindowsMargins() {
    let frame = HistoryChartFrame(width: 700, height: 220)
    #expect(frame.isDrawable)
    #expect(frame.plotWidth == 646)       // 700 - 46 - 8
    #expect(frame.plotBottom == 166)      // 220 - 18 - 16 - 10 - 10
    #expect(frame.plotHeight == 158)      // 166 - 8
    #expect(frame.x(slot: 0) == 46)
    #expect(frame.x(slot: 1440) == 692)
    #expect(frame.y(watts: 0, axisMax: 10) == 166)
    #expect(frame.y(watts: 10, axisMax: 10) == 8)
    #expect(frame.y(watts: 5, axisMax: 10) == 87)
}

@Test func aChartThatIsTooSmallToReadIsNotDrawn() {
    #expect(!HistoryChartFrame(width: 199, height: 220).isDrawable)
    #expect(!HistoryChartFrame(width: 700, height: 119).isDrawable)
    #expect(HistoryChartFrame(width: 200, height: 120).isDrawable)
}
