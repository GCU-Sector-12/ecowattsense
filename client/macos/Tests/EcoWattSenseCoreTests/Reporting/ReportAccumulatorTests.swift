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

@Test func unpluggingInTheMiddleKeepsBothPartsOfTheInterval() {
    var accumulator = ReportAccumulator()
    var done: [ReportAccumulator.Interval] = []

    // Seconds 0 to 5 charge, seconds 6 to 10 run on the battery. A reading counts for the second before it.
    for second in 0...10 {
        let charging = second <= 5
        let finished = accumulator.add(
            milliwatts: 20_000,
            batteryMilliwatts: charging ? 10_000 : -20_000,
            wallMilliwatts: charging ? 30_000 : 0,
            at: at(Double(second)), reportInterval: 10
        )
        done.append(contentsOf: finished.map { [$0] } ?? [])
    }

    // Readings 1 to 5 charge: +10 W for 5 s. Readings 6 to 10 discharge: -20 W for 5 s.
    #expect(done.first?.batteryMicrojoules == 50_000_000 - 100_000_000)
    #expect(done.first?.wallMicrojoules == 150_000_000)  // 30 W for 5 s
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
