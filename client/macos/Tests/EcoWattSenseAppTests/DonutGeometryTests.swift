// DonutGeometryTests.swift: the angles, the percent and the texts of the donut "Energy by state (24 h)".
// The cases are those of Test-DonutGeometry.ps1 (the energy sums come from HistorySummary in Core).
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let now = ISO8601DateFormatter().date(from: "2026-11-14T12:00:00Z")!

private func at(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text) ?? Date(timeIntervalSince1970: 0)
}

private func row(_ end: String, _ watts: Double?, _ state: ActivityState?, _ seconds: Int = 3600) -> HistoryRow {
    HistoryRow(endUTC: at(end), seconds: seconds, onBattery: false, state: state, deviceW: watts, level: "L1")
}

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

@Test func theSlicesCarryTheSharesAndTheAnglesInTheOrderActiveIdleUnused() {
    let rows = [row("2026-11-14T10:00:00Z", 1000, .active), row("2026-11-14T09:00:00Z", 500, .idle), row("2026-11-14T08:00:00Z", 500, .unused)]
    let layout = DonutGeometry.build(rows: rows, now: now)
    #expect(layout.hasData)
    #expect(near(layout.totalKwh, 2))
    #expect(layout.slices.map(\.state) == [.active, .idle, .unused])
    #expect(near(layout.slices[0].percent, 50) && near(layout.slices[1].percent, 25) && near(layout.slices[2].percent, 25))
    #expect(near(layout.slices[0].sweepAngle, 180) && near(layout.slices[1].sweepAngle, 90) && near(layout.slices[2].sweepAngle, 90))
    #expect(near(layout.slices[0].startAngle, 0) && near(layout.slices[1].startAngle, 180) && near(layout.slices[2].startAngle, 270))
    #expect(near(layout.slices[1].kwh, 0.5) && near(layout.slices[2].kwh, 0.5))
}

@Test func noRowsGiveAnEmptyDonut() {
    let layout = DonutGeometry.build(rows: [], now: now)
    #expect(!layout.hasData)
    #expect(layout.totalKwh == 0)
    #expect(layout.slices.count == 3)
    #expect(layout.slices.allSatisfy { $0.sweepAngle == 0 })
}

@Test func unusableRowsAreLeftOut() {
    let bad = [
        row("2026-11-14T10:00:00Z", nil, .active), row("2026-11-14T10:00:00Z", 500, nil), row("2026-11-14T10:00:00Z", -5, .active),
    ]
    #expect(!DonutGeometry.build(rows: bad, now: now).hasData)
    let mixed = bad + [row("2026-11-14T10:00:00Z", 1000, .idle)]
    let layout = DonutGeometry.build(rows: mixed, now: now)
    #expect(layout.hasData && near(layout.totalKwh, 1))
    #expect(!DonutGeometry.build(rows: [row("2026-11-14T10:00:00Z", 0, .active)], now: now).hasData)
}

@Test func oneStateGivesOneFullRing() {
    let idle = DonutGeometry.build(rows: [row("2026-11-14T10:00:00Z", 100, .idle)], now: now)
    #expect(near(idle.slices[1].startAngle, 0) && near(idle.slices[1].sweepAngle, 360) && near(idle.slices[1].percent, 100))
    #expect(idle.slices[0].sweepAngle == 0 && idle.slices[2].sweepAngle == 0)
    let unused = DonutGeometry.build(rows: [row("2026-11-14T10:00:00Z", 100, .unused)], now: now)
    #expect(near(unused.slices[2].sweepAngle, 360))
}

@Test func thirdsStillCloseTheRingAtThreeHundredSixtyDegrees() {
    let rows = [row("2026-11-14T10:00:00Z", 100, .active, 60), row("2026-11-14T10:00:00Z", 100, .idle, 60), row("2026-11-14T10:00:00Z", 100, .unused, 60)]
    let slices = DonutGeometry.build(rows: rows, now: now).slices
    #expect(near(slices.map(\.sweepAngle).reduce(0, +), 360))
    #expect(near(slices[2].startAngle + slices[2].sweepAngle, 360))
    #expect(near(slices[1].startAngle, slices[0].startAngle + slices[0].sweepAngle))
    #expect(near(slices[2].startAngle, slices[1].startAngle + slices[1].sweepAngle))
}

@Test func manyOddValuesAlwaysAddUpTo360() {
    var generator = SystemRandomNumberGenerator()
    for _ in 0..<200 {
        let rows = [ActivityState.active, .idle, .unused].map {
            row("2026-11-14T10:00:00Z", Double.random(in: 0.01...97.3, using: &generator), $0, Int.random(in: 1...900, using: &generator))
        }
        let slices = DonutGeometry.build(rows: rows, now: now).slices
        #expect(near(slices.map(\.sweepAngle).reduce(0, +), 360))
    }
}

@Test func onlyTheLastTwentyFourHoursCount() {
    #expect(!DonutGeometry.build(rows: [row("2026-11-13T12:00:00Z", 100, .active)], now: now).hasData)
    #expect(DonutGeometry.build(rows: [row("2026-11-13T12:00:01Z", 100, .active)], now: now).hasData)
    #expect(!DonutGeometry.build(rows: [row("2026-11-12T12:00:00Z", 100, .active)], now: now).hasData)
}

@Test func pointsOnTheCircleStartAtTheTop() {
    let top = DonutGeometry.pointOnCircle(centreX: 100, centreY: 100, radius: 50, degrees: 0)
    let right = DonutGeometry.pointOnCircle(centreX: 100, centreY: 100, radius: 50, degrees: 90)
    #expect(near(top.x, 100) && near(top.y, 50))
    #expect(near(right.x, 150) && near(right.y, 100))
}

@Test func theCentreTextShowsTheTotalAndTheLegendTheWordsAndPercent() {
    let rows = [row("2026-11-14T10:00:00Z", 1000, .active), row("2026-11-14T09:00:00Z", 500, .idle), row("2026-11-14T08:00:00Z", 500, .unused)]
    let text = DonutText.make(DonutGeometry.build(rows: rows, now: now))
    #expect(text.total == "2.00")
    #expect(text.caption == "kWh in 24 h")
    #expect(text.legend.map(\.word) == ["Active", "Idle", "Unused"])
    #expect(text.legend.map(\.percent) == ["50.0 %", "25.0 %", "25.0 %"])
}

@Test func withoutDataTheCentreSaysNoDataAndTheLegendShowsDashes() {
    let text = DonutText.make(DonutGeometry.build(rows: [], now: now))
    #expect(text.total == "No data")
    #expect(text.caption == "")
    #expect(text.legend.map(\.word) == ["Active", "Idle", "Unused"])
    #expect(text.legend.map(\.percent) == ["-", "-", "-"])
}
