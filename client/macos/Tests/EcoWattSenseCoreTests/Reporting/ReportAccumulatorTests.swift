import Foundation
import Testing
@testable import EcoWattSenseCore

private func at(_ second: Double) -> Date {
    Date(timeIntervalSince1970: 1_000_000 + second)
}

/// One reading of `watts` every second, from second 0 to `last`.
private func feed(_ accumulator: inout ReportAccumulator, watts: Double, to last: Int, interval: TimeInterval) -> [ReportAccumulator.Interval] {
    (0...last).compactMap { accumulator.add(milliwatts: watts * 1000, at: at(Double($0)), reportInterval: interval) }
}

/// One reading per second with all three powers, from second 0 to `last`.
private func feed(
    _ accumulator: inout ReportAccumulator,
    load: Double, battery: Double, wall: Double, to last: Int, interval: TimeInterval
) -> [ReportAccumulator.Interval] {
    (0...last).compactMap {
        accumulator.add(
            milliwatts: load * 1000, batteryMilliwatts: battery * 1000, wallMilliwatts: wall * 1000,
            at: at(Double($0)), reportInterval: interval
        )
    }
}

@Test func anIntervalIsCompleteWhenTheReportIntervalHasPassed() {
    var accumulator = ReportAccumulator()

    let done = feed(&accumulator, watts: 20, to: 25, interval: 10)

    #expect(done.count == 2)
    #expect(done.map(\.seconds) == [10, 10])
    #expect(done.map(\.end) == [at(10), at(20)])
}

@Test func theEnergyIsPowerTimesTime() {
    var accumulator = ReportAccumulator()

    let done = feed(&accumulator, watts: 20, to: 10, interval: 10)

    // 20 W for 10 s is 200 J, which is 200,000,000 microjoules.
    #expect(done.first?.deviceMicrojoules == 200_000_000)
}

@Test func theFirstReadingOnlyStartsTheInterval() {
    var accumulator = ReportAccumulator()

    let first = accumulator.add(milliwatts: 50_000, at: at(0), reportInterval: 10)

    #expect(first == nil)
    #expect(accumulator.intervalStart == at(0))
}

@Test func theNextIntervalStartsWhereTheLastOneEnded() {
    var accumulator = ReportAccumulator()

    _ = feed(&accumulator, watts: 20, to: 10, interval: 10)

    #expect(accumulator.intervalStart == at(10))
}

@Test func aPauseInTheReadingsCountsAsAtMostFiveSeconds() {
    var accumulator = ReportAccumulator()
    _ = accumulator.add(milliwatts: 10_000, at: at(0), reportInterval: 100)

    // Nothing for 90 s (the Mac slept), then one reading.
    let done = accumulator.add(milliwatts: 10_000, at: at(90), reportInterval: 60)

    // The interval is 90 s long, but only 5 s of it count: 10 W x 5 s = 50 J.
    #expect(done?.seconds == 90)
    #expect(done?.deviceMicrojoules == 50_000_000)
}

@Test func sleepMakesAShortReportAndTheNextReadingStartsANewInterval() {
    var accumulator = ReportAccumulator()
    _ = feed(&accumulator, watts: 10, to: 4, interval: 300)

    let short = accumulator.closeForSleep()
    let afterWake = accumulator.add(milliwatts: 10_000, at: at(5000), reportInterval: 300)

    #expect(short?.seconds == 4)
    #expect(short?.deviceMicrojoules == 40_000_000)
    #expect(afterWake == nil)
    #expect(accumulator.intervalStart == at(5000))
}

@Test func sleepWithNothingMeasuredMakesNoReport() {
    var accumulator = ReportAccumulator()

    #expect(accumulator.closeForSleep() == nil)
    _ = accumulator.add(milliwatts: 10_000, at: at(0), reportInterval: 300)
    #expect(accumulator.closeForSleep() == nil)  // 0 seconds
}

@Test func reportNowEndsTheIntervalAndStartsTheNextOneAtTheSamePlace() {
    var accumulator = ReportAccumulator()
    _ = feed(&accumulator, watts: 10, to: 7, interval: 300)

    let early = accumulator.closeNow()

    #expect(early?.seconds == 7)
    #expect(accumulator.intervalStart == at(7))
}

@Test func negativePowerIsNotCounted() {
    var accumulator = ReportAccumulator()

    let done = feed(&accumulator, watts: -5, to: 10, interval: 10)

    #expect(done.first?.deviceMicrojoules == 0)
}

// MARK: - Battery and wall

@Test func chargingAddsEnergyToTheBatteryAndToTheWall() {
    var accumulator = ReportAccumulator()

    // The Mac uses 20 W, 14 W go into the battery, the socket gives 38 W (the adapter loses 4 W).
    let done = feed(&accumulator, load: 20, battery: 14, wall: 38, to: 10, interval: 10)

    #expect(done.first?.deviceMicrojoules == 200_000_000)
    #expect(done.first?.batteryMicrojoules == 140_000_000)
    #expect(done.first?.wallMicrojoules == 380_000_000)
}

@Test func runningOnTheBatteryGivesNegativeBatteryEnergyAndNothingFromTheWall() {
    var accumulator = ReportAccumulator()

    let done = feed(&accumulator, load: 20, battery: -20, wall: 0, to: 10, interval: 10)

    #expect(done.first?.batteryMicrojoules == -200_000_000)
    #expect(done.first?.wallMicrojoules == 0)
}

/// One reading per second with the given power source, from `first` to `last`. Plugged in the
/// Mac uses 20 W and the socket gives 30 W; on the battery the battery gives 20 W and the socket 0.
private func feedSource(
    _ accumulator: inout ReportAccumulator, onBattery: (Int) -> Bool, from first: Int, to last: Int, interval: TimeInterval
) -> [ReportAccumulator.Interval] {
    (first...last).compactMap {
        let battery = onBattery($0)
        return accumulator.add(
            milliwatts: 20_000, batteryMilliwatts: battery ? -20_000 : 10_000, wallMilliwatts: battery ? 0 : 30_000,
            onBattery: battery, at: at(Double($0)), reportInterval: interval
        )
    }
}

@Test func unpluggingInTheMiddleGivesTwoIntervalsThatNeverMixThePowerSources() {
    var accumulator = ReportAccumulator()

    // Readings 0 to 5 are plugged in, readings 6 to 10 are on the battery. A reading counts for the second before it.
    var done = feedSource(&accumulator, onBattery: { $0 >= 6 }, from: 0, to: 10, interval: 10)
    done += [accumulator.closeNow()].compactMap { $0 }

    #expect(done.count == 2)
    #expect(done.map(\.onBattery) == [false, true])
    #expect(done.map(\.seconds) == [5, 5])
    #expect(done[0].wallMicrojoules == 150_000_000)  // 30 W for 5 s
    #expect(done[0].batteryMicrojoules == 50_000_000)
    #expect(done[1].wallMicrojoules == 0)
    #expect(done[1].batteryMicrojoules == -100_000_000)
}

@Test func pluggingInInTheMiddleGivesTwoIntervalsThatNeverMixThePowerSources() {
    var accumulator = ReportAccumulator()

    var done = feedSource(&accumulator, onBattery: { $0 <= 5 }, from: 0, to: 10, interval: 10)
    done += [accumulator.closeNow()].compactMap { $0 }

    #expect(done.count == 2)
    #expect(done.map(\.onBattery) == [true, false])
    #expect(done[0].wallMicrojoules == 0)
    #expect(done[1].wallMicrojoules == 150_000_000)
}

@Test func noChangeOfPowerSourceGivesOneInterval() {
    var accumulator = ReportAccumulator()

    let done = feedSource(&accumulator, onBattery: { _ in false }, from: 0, to: 10, interval: 10)

    #expect(done.count == 1)
    #expect(done[0].seconds == 10)
    #expect(done[0].wallMicrojoules == 300_000_000)
}

@Test func splittingAtAChangeDoesNotLoseOrAddEnergy() {
    var split = ReportAccumulator()
    var whole = ReportAccumulator()

    var parts = feedSource(&split, onBattery: { $0 >= 6 }, from: 0, to: 10, interval: 10)
    parts += [split.closeNow()].compactMap { $0 }
    var one = feedSource(&whole, onBattery: { _ in false }, from: 0, to: 10, interval: 10)
    one += [whole.closeNow()].compactMap { $0 }

    // The same readings, only the source flag differs, so the device energy must add up to the same.
    #expect(parts.map(\.deviceMicrojoules).reduce(0, +) == one.map(\.deviceMicrojoules).reduce(0, +))
    #expect(parts.map(\.seconds).reduce(0, +) == 10)
}

@Test func aChangeOnTheFirstReadingOfAnIntervalMakesNoEmptyReport() {
    var accumulator = ReportAccumulator()
    let done = feedSource(&accumulator, onBattery: { $0 >= 1 }, from: 0, to: 4, interval: 100)
        + [accumulator.closeNow()].compactMap { $0 }

    // Reading 0 is plugged in and alone (under 1 s, no energy), so only the battery interval is reported.
    #expect(done.count == 1)
    #expect(done[0].onBattery)
    #expect(done[0].wallMicrojoules == 0)
}

@Test func theFirstReadingEverSetsThePowerSource() {
    var accumulator = ReportAccumulator()

    // The first reading is on the battery: a change to plugged in at the second reading must split.
    _ = accumulator.add(milliwatts: 20_000, onBattery: true, at: at(0), reportInterval: 100)
    _ = accumulator.add(milliwatts: 20_000, onBattery: true, at: at(3), reportInterval: 100)
    let closed = accumulator.add(milliwatts: 20_000, wallMilliwatts: 30_000, onBattery: false, at: at(4), reportInterval: 100)

    #expect(closed?.onBattery == true)
    #expect(closed?.seconds == 3)
}

@Test func severalChangesInAFewSecondsNeverMixTheSourcesAndKeepTheTotalEnergy() {
    var accumulator = ReportAccumulator()
    let flags = [false, false, true, false, true, true, false, false]

    var done = feedSource(&accumulator, onBattery: { flags[$0] }, from: 0, to: 7, interval: 100)
    done += [accumulator.closeNow()].compactMap { $0 }

    #expect(done.allSatisfy { !$0.onBattery || $0.wallMicrojoules == 0 })
    #expect(done.map(\.deviceMicrojoules).reduce(0, +) == 140_000_000)  // 20 W for 7 s
}

@Test func aChangeAfterAPauseCountsTheGapAtMostFiveSecondsInTheNewInterval() {
    var accumulator = ReportAccumulator()
    _ = accumulator.add(milliwatts: 20_000, wallMilliwatts: 30_000, onBattery: false, at: at(0), reportInterval: 100)
    _ = accumulator.add(milliwatts: 20_000, wallMilliwatts: 30_000, onBattery: false, at: at(2), reportInterval: 100)
    let closed = accumulator.add(milliwatts: 20_000, onBattery: true, at: at(60), reportInterval: 100)

    #expect(closed?.onBattery == false)
    #expect(closed?.seconds == 2)
    #expect(accumulator.closeNow()?.deviceMicrojoules == 100_000_000)  // 20 W for the 5 s limit
}

@Test func aChangeThatAlsoCompletesTheIntervalLosesNothing() {
    var accumulator = ReportAccumulator()
    _ = accumulator.add(milliwatts: 20_000, wallMilliwatts: 30_000, onBattery: false, at: at(0), reportInterval: 3)
    _ = accumulator.add(milliwatts: 20_000, wallMilliwatts: 30_000, onBattery: false, at: at(1), reportInterval: 3)
    let closed = accumulator.add(milliwatts: 20_000, onBattery: true, at: at(4), reportInterval: 3)
    let rest = accumulator.add(milliwatts: 20_000, onBattery: true, at: at(5), reportInterval: 3)

    #expect(closed?.onBattery == false)
    #expect(closed?.deviceMicrojoules == 20_000_000)
    #expect(rest?.onBattery == true)
    #expect(rest?.deviceMicrojoules == 80_000_000)  // 3 s gap of reading 4 plus 1 s of reading 5, 20 W
}

/// Fixed orders of the power source (true = on the battery), one flag for each second.
private let sourceSequences: [[Bool]] = [
    [false, true], [true, false], [false, false, true, true, false], [true, false, true, false, true, false],
    [false, true, true, true, true, true, true, true, true, true, true, true, false],
    [true, true, true, true, true, true, true, true, true, true, true, true, true],
]

/// The server refuses a report with wall energy on the battery, so no order of the two sources may make one.
@Test(arguments: sourceSequences, [3.0, 5.0, 100.0])
func noIntervalOnTheBatteryHasWallEnergyForAnyFixedSequence(flags: [Bool], length: Double) {
    var accumulator = ReportAccumulator()
    var done = feedSource(&accumulator, onBattery: { flags[$0] }, from: 0, to: flags.count - 1, interval: length)
    done += [accumulator.closeNow()].compactMap { $0 }
    #expect(done.allSatisfy { !$0.onBattery || $0.wallMicrojoules == 0 })
}

@Test func aPauseCountsAtMostFiveSecondsForTheBatteryAndTheWallToo() {
    var accumulator = ReportAccumulator()
    _ = accumulator.add(milliwatts: 10_000, batteryMilliwatts: 5_000, wallMilliwatts: 17_000, at: at(0), reportInterval: 100)

    let done = accumulator.add(
        milliwatts: 10_000, batteryMilliwatts: 5_000, wallMilliwatts: 17_000, at: at(90), reportInterval: 60
    )

    #expect(done?.batteryMicrojoules == 25_000_000)  // 5 W x 5 s
    #expect(done?.wallMicrojoules == 85_000_000)  // 17 W x 5 s
}

@Test func negativeWallPowerIsNotCounted() {
    var accumulator = ReportAccumulator()

    let done = feed(&accumulator, load: 5, battery: 0, wall: -3, to: 10, interval: 10)

    #expect(done.first?.wallMicrojoules == 0)
}

@Test func readingsWithoutBatteryOrWallLeaveThemAtZero() {
    var accumulator = ReportAccumulator()

    let done = feed(&accumulator, watts: 20, to: 10, interval: 10)

    #expect(done.first?.batteryMicrojoules == 0)
    #expect(done.first?.wallMicrojoules == 0)
}

// MARK: - State

private func settings(idle: Int = 600, unused: Int = 3600) -> ServerSettings {
    var settings = ServerSettings.standard
    settings.idleThresholdSeconds = idle
    settings.unusedThresholdSeconds = unused
    return settings
}

@Test func theStateFollowsTheIdleTime() {
    #expect(StateClassifier.state(idleSeconds: 0, settings: settings()) == .active)
    #expect(StateClassifier.state(idleSeconds: 599, settings: settings()) == .active)
    #expect(StateClassifier.state(idleSeconds: 600, settings: settings()) == .idle)
    #expect(StateClassifier.state(idleSeconds: 3599, settings: settings()) == .idle)
    #expect(StateClassifier.state(idleSeconds: 3600, settings: settings()) == .unused)
}

@Test func theThresholdsComeFromTheServer() {
    #expect(StateClassifier.state(idleSeconds: 120, settings: settings(idle: 60, unused: 300)) == .idle)
    #expect(StateClassifier.state(idleSeconds: 300, settings: settings(idle: 60, unused: 300)) == .unused)
}

@Test func theStateCodesAreTheOnesOfTheServer() {
    #expect(ActivityState.active.rawValue == 2)
    #expect(ActivityState.idle.rawValue == 1)
    #expect(ActivityState.unused.rawValue == 0)
}
