import Foundation
import Testing
@testable import EcoWattSenseCore

/// A poll of the SMC taken from a real capture (MacBook Pro M4 Pro, polled
/// about twice a second). `pack` is battery power in watts, positive while charging.
private struct Row {
    let time: Double
    let pstr: Double
    let pdtr: Double
    let pack: Double
}

private func reading(_ row: Row) -> SMCReading {
    // 12.5 V, so the current in mA is the power in W times 80.
    SMCReading(
        systemWatts: row.pstr, adapterWatts: row.pdtr,
        batteryMillivolts: 12500, batteryMilliamps: row.pack * 80,
        date: Date(timeIntervalSince1970: 1_000_000 + row.time)
    )
}

/// Charger connected, battery charging at about 15.5 W.
private let onAdapter: [Row] = [
    Row(time: 0.00, pstr: 16.46, pdtr: 41.32, pack: 15.60),
    Row(time: 0.51, pstr: 16.46, pdtr: 41.32, pack: 15.56),
    Row(time: 1.02, pstr: 25.76, pdtr: 36.48, pack: 15.56),
    Row(time: 1.53, pstr: 25.76, pdtr: 36.48, pack: 15.57),
    Row(time: 2.04, pstr: 20.91, pdtr: 30.40, pack: 15.49),
    Row(time: 2.55, pstr: 20.91, pdtr: 30.40, pack: 15.49),
    Row(time: 3.06, pstr: 14.92, pdtr: 30.32, pack: 15.49),
    Row(time: 3.58, pstr: 14.92, pdtr: 30.32, pack: 15.49),
]

/// Charger removed, the load jumps between 13 and 25 W.
private let onBattery: [Row] = [
    Row(time: 5.12, pstr: 11.96, pdtr: 0, pack: -15.68),
    Row(time: 5.63, pstr: 11.96, pdtr: 0, pack: -15.68),
    Row(time: 6.14, pstr: 15.68, pdtr: 0, pack: -13.67),
    Row(time: 6.65, pstr: 15.68, pdtr: 0, pack: -13.67),
    Row(time: 7.16, pstr: 13.67, pdtr: 0, pack: -13.63),
    Row(time: 7.66, pstr: 13.67, pdtr: 0, pack: -13.63),
    Row(time: 8.17, pstr: 13.63, pdtr: 0, pack: -17.18),
    Row(time: 8.68, pstr: 13.63, pdtr: 0, pack: -17.18),
    Row(time: 9.19, pstr: 17.18, pdtr: 0, pack: -16.20),
    Row(time: 9.70, pstr: 17.18, pdtr: 0, pack: -16.20),
    Row(time: 10.21, pstr: 16.20, pdtr: 0, pack: -14.91),
    Row(time: 10.72, pstr: 16.20, pdtr: 0, pack: -14.91),
    Row(time: 11.23, pstr: 14.91, pdtr: 0, pack: -13.58),
    Row(time: 11.74, pstr: 14.91, pdtr: 0, pack: -13.58),
    Row(time: 12.25, pstr: 13.58, pdtr: 0, pack: -13.42),
    Row(time: 12.76, pstr: 13.58, pdtr: 0, pack: -13.42),
    Row(time: 13.27, pstr: 13.42, pdtr: 0, pack: -15.56),
    Row(time: 13.77, pstr: 13.42, pdtr: 0, pack: -15.56),
    Row(time: 14.29, pstr: 15.56, pdtr: 0, pack: -24.69),
    Row(time: 14.80, pstr: 15.56, pdtr: 0, pack: -24.69),
    Row(time: 15.31, pstr: 24.69, pdtr: 0, pack: -17.09),
    Row(time: 15.82, pstr: 24.69, pdtr: 0, pack: -17.09),
]

private func align(_ rows: [Row]) -> [LiveReadings] {
    var aligner = TickAligner()
    return rows.compactMap { aligner.ingest(reading($0)) }
}

private func batteryWatts(_ live: LiveReadings) -> Double {
    (live.batteryMillivolts ?? 0) * (live.batteryMilliamps ?? 0) / 1_000_000
}

// MARK: - The numbers add up after alignment

@Test func onBatteryTheSystemPowerEqualsTheBatteryPowerAfterAlignment() {
    let readings = align(onBattery)
    #expect(!readings.isEmpty)
    for live in readings {
        // The battery gives the power the system uses (negative sign).
        #expect(abs((live.systemWatts ?? 0) + batteryWatts(live)) < 0.02)
    }
}

@Test func withoutAlignmentTheSameNumbersDisagreeByWatts() {
    // The old way: PSTR and the battery taken from the same poll.
    let worst = onBattery.map { abs($0.pstr + $0.pack) }.max() ?? 0
    #expect(worst > 5)
}

@Test func onTheAdapterInputMinusSystemEqualsTheBatteryAfterAlignment() {
    let readings = align(onAdapter)
    #expect(readings.count == 3)
    for live in readings {
        let balance = (live.adapterWatts ?? 0) - (live.systemWatts ?? 0)
        #expect(abs(balance - batteryWatts(live)) < 0.05)
    }
}

@Test func withoutAlignmentTheAdapterBalanceIsWrongByWatts() {
    let worst = onAdapter.map { abs(($0.pdtr - $0.pstr) - $0.pack) }.max() ?? 0
    #expect(worst > 5)
}

// MARK: - When it gives a reading

@Test func theFirstPollGivesNothingYet() {
    var aligner = TickAligner()
    #expect(aligner.ingest(reading(onBattery[0])) == nil)
}

@Test func nothingIsGivenWhileTheSystemPowerStaysTheSame() {
    var aligner = TickAligner()
    _ = aligner.ingest(reading(onBattery[0]))
    #expect(aligner.ingest(reading(onBattery[1])) == nil)
}

@Test func theReadingIsDatedWhenItReallyHappened() {
    // The poll before the new tick was at 5.63 s. The numbers happened 1.5 s earlier.
    var aligner = TickAligner()
    _ = aligner.ingest(reading(onBattery[0]))
    _ = aligner.ingest(reading(onBattery[1]))
    let live = aligner.ingest(reading(onBattery[2]))
    #expect(live?.date == Date(timeIntervalSince1970: 1_000_000 + 5.63 - TickAligner.latency))
}

@Test func aStuckSystemPowerStillGivesAReadingAfterTheWait() {
    var aligner = TickAligner()
    let stuck = (0..<10).map { Row(time: Double($0), pstr: 12, pdtr: 0, pack: -12) }
    let emitted = stuck.compactMap { aligner.ingest(reading($0)) }
    // Polls at 0, 1, 2 ... 9 s. The first reading comes at 3 s, the next at 6 s, then 9 s.
    #expect(emitted.count == 3)
}
