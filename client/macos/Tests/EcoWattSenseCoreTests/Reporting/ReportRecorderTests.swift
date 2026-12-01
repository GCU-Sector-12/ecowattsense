import Foundation
import Testing
@testable import EcoWattSenseCore

private let deviceID = UUID(uuidString: "5F0C1E7A-3B9D-4C1E-8A52-0D6E4F7B9A11")!

/// Plugged in, battery full: the socket gives exactly what the Mac uses.
private func snapshot(second: Double, watts: Double = 20) -> SystemPowerSnapshot {
    SystemPowerSnapshot(
        state: .pluggedIn,
        systemLoadMilliwatts: watts * 1000,
        batteryMilliwatts: 0,
        adapterInputMilliwatts: watts * 1000,
        adapterLossMilliwatts: 0,
        batteryPercent: 100,
        date: Date(timeIntervalSince1970: 1_800_000_000 + second)
    )
}

/// On the battery: the battery gives what the Mac uses, the socket gives nothing.
private func batterySnapshot(second: Double, watts: Double = 20) -> SystemPowerSnapshot {
    SystemPowerSnapshot(
        state: .battery,
        systemLoadMilliwatts: watts * 1000,
        batteryMilliwatts: -watts * 1000,
        adapterInputMilliwatts: 0,
        adapterLossMilliwatts: 0,
        batteryPercent: 80,
        date: Date(timeIntervalSince1970: 1_800_000_000 + second)
    )
}

/// The Mac uses `load` watts, `charge` watts go into the battery, and the socket gives load + charge + loss.
private func chargingSnapshot(second: Double, load: Double = 20, charge: Double = 14, loss: Double = 4) -> SystemPowerSnapshot {
    SystemPowerSnapshot(
        state: .charging,
        systemLoadMilliwatts: load * 1000,
        batteryMilliwatts: charge * 1000,
        adapterInputMilliwatts: (load + charge) * 1000,
        adapterLossMilliwatts: loss * 1000,
        batteryPercent: 60,
        date: Date(timeIntervalSince1970: 1_800_000_000 + second)
    )
}

private struct Setup {
    let recorder: ReportRecorder
    let store: FileReportStore
    let probe: FakeProbe
    let wakes: Counter
}

private func setup(interval: Int = 10, probe: FakeProbe = FakeProbe()) -> Setup {
    let store = makeStore()
    var settings = ServerSettings.standard
    settings.reportIntervalSeconds = interval
    let wakes = Counter()
    let recorder = ReportRecorder(
        deviceID: deviceID, probe: probe, store: store, settings: SettingsBox(server: settings),
        onReport: { wakes.increment() }
    )
    return Setup(recorder: recorder, store: store, probe: probe, wakes: wakes)
}

@Test func readingsBecomeReportsOfTheRightLengthAndEnergy() async {
    let run = setup(interval: 10)

    for second in 0...25 { run.recorder.send(.reading(snapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 2 })
    let reports = await run.store.unsent(limit: 10).map(\.report)
    #expect(reports.map(\.intervalSeconds) == [10, 10])
    #expect(reports.map(\.energyMicrojoules) == [200_000_000, 200_000_000])
    #expect(reports.first?.timestamp == Date(timeIntervalSince1970: 1_800_000_010))
    run.recorder.stop()
}

// MARK: - Charging

@Test func chargingIsInTheEnergyFromTheSocketAndInTheBatteryEnergy() async {
    let run = setup(interval: 10)

    for second in 0...10 { run.recorder.send(.reading(chargingSnapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.energyMicrojoules == 380_000_000)  // from the socket: (20 + 14 + 4) W for 10 s
    #expect(report?.batteryEnergyMicrojoules == 140_000_000)  // into the battery: 14 W for 10 s
    #expect(report?.deviceEnergyMicrojoules == 200_000_000)  // the Mac itself: 20 W for 10 s
    run.recorder.stop()
}

@Test func onTheBatteryTheEnergyFromTheSocketIsAnExplicitZero() async {
    let run = setup(interval: 10)

    for second in 0...10 { run.recorder.send(.reading(batterySnapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.energyMicrojoules == 0)  // not nil: a missing number would be estimated by the server
    #expect(report?.batteryEnergyMicrojoules == -200_000_000)
    #expect(report?.deviceEnergyMicrojoules == 200_000_000)
    run.recorder.stop()
}

@Test func unpluggingInTheMiddleGivesReportsTheServerAccepts() async {
    let run = setup(interval: 10)

    for second in 0...5 { run.recorder.send(.reading(snapshot(second: Double(second)))) }
    for second in 6...10 { run.recorder.send(.reading(batterySnapshot(second: Double(second)))) }
    run.recorder.send(.reportNow)

    #expect(await eventually { await run.store.counts().unsent == 2 })
    let reports = await run.store.unsent(limit: 10).map(\.report)
    #expect(reports.map(\.onBattery) == [false, true])
    #expect(reports.map(\.energyMicrojoules) == [100_000_000, 0])  // the server refuses energy above 0 on the battery
    run.recorder.stop()
}

@Test func aReportOnTheBatteryIsStillMadeAndKeepsTheState() async {
    let probe = FakeProbe()
    probe.setIdle(5)
    let run = setup(interval: 10, probe: probe)

    for second in 0...10 { run.recorder.send(.reading(batterySnapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.state == .active)
    #expect(report?.intervalSeconds == 10)
    run.recorder.stop()
}

@Test func theServerIsToldWhenAReportIsReady() async {
    let run = setup(interval: 5)

    for second in 0...12 { run.recorder.send(.reading(snapshot(second: Double(second)))) }

    #expect(await eventually { run.wakes.value == 2 })
    run.recorder.stop()
}

@Test func theReportCarriesWhatTheProbeSaw() async {
    let probe = FakeProbe()
    probe.setIdle(700)
    probe.setLocked(true)
    // The first call sets the start of the CPU count. The second gives the load of the interval.
    probe.setCPU([nil, 37.46])
    let run = setup(interval: 5, probe: probe)

    for second in 0...5 { run.recorder.send(.reading(snapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.deviceID == deviceID)
    #expect(report?.state == .idle)  // 700 s idle is over the 600 s threshold
    #expect(report?.idleSeconds == 700)
    #expect(report?.screenLocked == true)
    #expect(report?.cpuPercent == 37.5)
    #expect(report?.os == "macos")
    #expect(report?.deviceType == "laptop")
    run.recorder.stop()
}

@Test func goingToSleepMakesAShortReport() async {
    let run = setup(interval: 300)
    for second in 0...6 { run.recorder.send(.reading(snapshot(second: Double(second), watts: 10))) }

    run.recorder.send(.willSleep)

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.intervalSeconds == 6)
    #expect(report?.energyMicrojoules == 60_000_000)
    run.recorder.stop()
}

@Test func afterSleepTheLongPauseIsNotInTheNextReport() async {
    let run = setup(interval: 5)
    for second in 0...3 { run.recorder.send(.reading(snapshot(second: Double(second)))) }
    run.recorder.send(.willSleep)

    // Eight hours later the Mac wakes up.
    let morning = 8 * 3600.0
    for second in 0...5 { run.recorder.send(.reading(snapshot(second: morning + Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 2 })
    let reports = await run.store.unsent(limit: 10).map(\.report)
    #expect(reports.map(\.intervalSeconds) == [3, 5])
    #expect(reports.last?.energyMicrojoules == 100_000_000)  // 20 W for 5 s, nothing from the night
    run.recorder.stop()
}

@Test func reportNowEndsTheIntervalAtOnce() async {
    let run = setup(interval: 300)
    for second in 0...8 { run.recorder.send(.reading(snapshot(second: Double(second)))) }

    run.recorder.send(.reportNow)

    #expect(await eventually { await run.store.counts().unsent == 1 })
    #expect(await run.store.unsent(limit: 1).first?.report.intervalSeconds == 8)
    run.recorder.stop()
}

@Test func theIntervalCanChangeWhileItRuns() async {
    let store = makeStore()
    let box = SettingsBox()
    var settings = ServerSettings.standard
    settings.reportIntervalSeconds = 1000
    box.update(server: settings)
    let recorder = ReportRecorder(deviceID: deviceID, probe: FakeProbe(), store: store, settings: box, onReport: {})
    for second in 0...4 { recorder.send(.reading(snapshot(second: Double(second)))) }

    box.setIntervalFromCommand(5)
    for second in 5...6 { recorder.send(.reading(snapshot(second: Double(second)))) }

    #expect(await eventually { await store.counts().unsent == 1 })
    recorder.stop()
}

@Test func readingsAreHandledInTheOrderTheyWereSent() async {
    let run = setup(interval: 100)

    for second in 0...100 { run.recorder.send(.reading(snapshot(second: Double(second), watts: 10))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    #expect(await run.store.unsent(limit: 1).first?.report.energyMicrojoules == 1_000_000_000)  // 10 W for 100 s
    run.recorder.stop()
}

// MARK: - The settings in force

@Test func aCommandChangesTheIntervalUntilTheServerChangesItsSettings() {
    let box = SettingsBox()
    var settings = ServerSettings.standard
    settings.settingsVersion = 1
    box.update(server: settings)

    box.setIntervalFromCommand(60)
    #expect(box.current.reportIntervalSeconds == 60)

    settings.settingsVersion = 2
    settings.reportIntervalSeconds = 120
    box.update(server: settings)
    #expect(box.current.reportIntervalSeconds == 120)
}

@Test func theSameVersionKeepsTheIntervalFromTheCommand() {
    let box = SettingsBox()
    var settings = ServerSettings.standard
    settings.settingsVersion = 3
    box.update(server: settings)
    box.setIntervalFromCommand(60)

    box.update(server: settings)

    #expect(box.current.reportIntervalSeconds == 60)
}

@Test func launchFlagsWinOverEverything() {
    let box = SettingsBox(overrides: LocalOverrides(reportIntervalSeconds: 10, pingIntervalSeconds: 2))
    box.setIntervalFromCommand(60)

    #expect(box.current.reportIntervalSeconds == 10)
    #expect(box.current.pingIntervalSeconds == 2)
}

@Test func aReportOnTheBatteryIsMarkedOnBattery() async {
    let run = setup(interval: 10)
    for second in 0...10 { run.recorder.send(.reading(batterySnapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.onBattery == true)
    run.recorder.stop()
}

@Test func aReportOnTheGridIsNotMarkedOnBattery() async {
    let run = setup(interval: 5)
    for second in 0...5 { run.recorder.send(.reading(snapshot(second: Double(second)))) }

    #expect(await eventually { await run.store.counts().unsent == 1 })
    let report = await run.store.unsent(limit: 1).first?.report
    #expect(report?.onBattery == false)
    run.recorder.stop()
}
