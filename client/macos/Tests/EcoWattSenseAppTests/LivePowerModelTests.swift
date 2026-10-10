import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private struct FakeSystemSource: SystemPowerSource {
    let items: [SystemPowerSnapshot]
    let error: Error?

    func snapshots() -> AsyncThrowingStream<SystemPowerSnapshot, Error> {
        AsyncThrowingStream { continuation in
            items.forEach { continuation.yield($0) }
            continuation.finish(throwing: error)
        }
    }
}

private struct FakeChipSource: PowerSource {
    let items: [PowerSample]
    let arrivalDelay: TimeInterval = 0

    func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            items.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}

private func charging(date: Date = Date()) -> SystemPowerSnapshot {
    SystemPowerSnapshot(
        state: .charging, systemLoadMilliwatts: 20000, batteryMilliwatts: 26000,
        adapterInputMilliwatts: 41000, adapterLossMilliwatts: 4000, batteryPercent: 95, date: date
    )
}

/// 3000 mJ CPU and 200 mJ GPU in one second: 3.0 W and 0.2 W.
private let chips = PowerSample(
    elapsedSeconds: 1, cpuMillijoules: 3000, gpuMillijoules: 200, aneMillijoules: 0
)

@MainActor
private func model(system: [SystemPowerSnapshot], error: Error? = nil, chips: [PowerSample] = []) -> LivePowerModel {
    LivePowerModel(
        source: FakeChipSource(items: chips),
        systemSource: FakeSystemSource(items: system, error: error)
    )
}

/// Waits (up to 2 s) until the model has `count` points.
@MainActor
private func waitForPoints(_ model: LivePowerModel, count: Int) async {
    for _ in 0..<200 where model.history.count < count {
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

@MainActor @Test func aSystemReadingBecomesAPointWithWholeMacWallAndBattery() async {
    let model = model(system: [charging()])
    model.startSystem()
    await waitForPoints(model, count: 1)

    let values = model.history.first?.values
    #expect(values?[.wholeMac] == 20)
    #expect(values?[.wall] == 45)        // 41 W from the adapter plus 4 W loss
    #expect(values?[.battery] == 26)     // positive: charging
    #expect(values?[.cpu] == nil)
}

/// The chip sample arrives first, the whole Mac reading about a second later
/// (the SMC is late). The reading is dated half a second back, so it falls in
/// the second of the chip sample that has just arrived.
@MainActor @Test func theRestOfTheMacIsWorkedOutWhenTheWholeMacReadingArrives() async {
    let model = model(system: [charging(date: Date().addingTimeInterval(-0.5))], chips: [chips])
    model.startChips()
    await waitForPoints(model, count: 1)
    #expect(model.breakdown == nil)     // nothing to pair with yet

    model.startSystem()
    await waitForPoints(model, count: 3)

    // 20 W for the whole Mac, minus 3.2 W for the chips.
    let rest = model.breakdown?.restMilliwatts ?? 0
    #expect(abs(rest - 16800) < 1)
    #expect(model.breakdown?.cpuMilliwatts == 3000)
    #expect(model.history.contains { $0.values[.rest] != nil })
}

@MainActor @Test func theChipLinesAreDrawnWhereTheirSecondWas() async {
    let model = model(system: [], error: SystemPowerError.noBattery, chips: [chips])
    let before = Date()
    model.startChips()
    await waitForPoints(model, count: 1)

    // The middle of a one second interval is about half a second before it arrived.
    let drawnAt = model.history.first?.time ?? .distantPast
    #expect(before.timeIntervalSince(drawnAt) > 0.4)
    #expect(Date().timeIntervalSince(drawnAt) < 1.0)
}

@MainActor @Test func withoutTheWholeMacThereIsNoRestLine() async {
    let model = model(system: [], error: SystemPowerError.noBattery, chips: [chips])
    model.startSystem()
    for _ in 0..<200 where model.systemError == nil {
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    model.startChips()
    await waitForPoints(model, count: 1)

    let values = model.history.first?.values
    #expect(values?[.cpu] == 3)
    #expect(values?[.rest] == nil)
    #expect(values?[.wholeMac] == nil)
    // Without a whole Mac reading the breakdown is only the chips.
    #expect(model.breakdown?.cpuMilliwatts == 3000)
    #expect(model.breakdown?.restMilliwatts == nil)
}

@MainActor @Test func hidingTheDetailClearsTheLatestChipReading() async {
    let model = model(system: [charging()], chips: [chips])
    model.startChips()
    await waitForPoints(model, count: 1)
    model.stop()
    #expect(model.latest == nil)
    #expect(model.breakdown == nil)
}

@MainActor @Test func aFailedSystemReadingIsShownAsAnError() async {
    let model = model(system: [], error: SystemPowerError.noBattery)
    model.startSystem()
    for _ in 0..<200 where model.systemError == nil {
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    #expect(model.systemError == SystemPowerError.noBattery.errorDescription)
}

// MARK: - Several chip sources, one after the other

private struct FailingChipSource: PowerSource {
    let error: any Error
    let arrivalDelay: TimeInterval = 0

    func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { $0.finish(throwing: error) }
    }
}

@MainActor
private func chain(_ sources: [PowerSource]) -> LivePowerModel {
    LivePowerModel(
        sources: sources,
        systemSource: FakeSystemSource(items: [], error: SystemPowerError.noBattery)
    )
}

@MainActor
private func waitForStatus(_ model: LivePowerModel, _ done: (LivePowerModel.Status) -> Bool) async {
    for _ in 0..<300 where !done(model.status) {
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

@MainActor @Test func aSourceThatFailsHandsOverToTheNextOne() async {
    let model = chain([
        FailingChipSource(error: PowerMetricsError.passwordlessNotSet),
        FakeChipSource(items: [chips]),
    ])
    model.startChips()
    await waitForPoints(model, count: 1)

    #expect(model.latest?.cpuMillijoules == 3000)
    #expect(model.history.first?.values[.cpu] == 3)
}

@MainActor @Test func whenEverySourceFailsTheMissingSetupIsTheAdvice() async {
    let model = chain([
        FailingChipSource(error: PowerMetricsError.passwordlessNotSet),
        FailingChipSource(error: PowerMetricsError.passwordlessNotSet),
        FailingChipSource(error: IOReportError.countersNotUpdating),
    ])
    model.startChips()
    await waitForStatus(model) { if case .failed = $0 { return true } else { return false } }

    guard case .failed(let message) = model.status else {
        Issue.record("expected a failure, got \(model.status)")
        return
    }
    #expect(message.contains("one-time setup"))
    #expect(message.contains("install-passwordless-powermetrics.sh"))
}

@MainActor @Test func withoutAMissingSetupTheLastErrorIsShown() async {
    let model = chain([FailingChipSource(error: IOReportError.countersNotUpdating)])
    model.startChips()
    await waitForStatus(model) { if case .failed = $0 { return true } else { return false } }
    #expect(model.status == .failed(IOReportError.countersNotUpdating.errorDescription ?? ""))
}

@MainActor @Test func theSummaryNamesTheSetupEvenWhenItWasNotTheLastFailure() {
    let text = LivePowerModel.summary(of: [PowerMetricsError.passwordlessNotSet, PowerMetricsError.streamEnded])
    #expect(text.contains("one-time setup"))
}

private struct SampleThenFailureSource: PowerSource {
    let sample: PowerSample
    let arrivalDelay: TimeInterval = 0

    func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(sample)
            continuation.finish(throwing: IOReportError.countersNotUpdating)
        }
    }
}

@MainActor @Test func oldChipNumbersDoNotStayOnScreenAfterTheSourceFails() async {
    let model = chain([SampleThenFailureSource(sample: chips)])
    model.startChips()
    await waitForStatus(model) { if case .failed = $0 { return true } else { return false } }

    #expect(model.latest == nil)
    #expect(model.breakdown == nil)
}

@MainActor @Test func whenTheUserCancelsThePasswordTheNextSourceDoesNotAskAgain() async {
    let model = LivePowerModel(
        sources: [],
        fallbackSources: [
            FailingChipSource(error: PowerMetricsError.adminCancelled),
            FakeChipSource(items: [chips]),
        ],
        systemSource: FakeSystemSource(items: [], error: SystemPowerError.noBattery)
    )
    model.startChipsWithPassword()
    await waitForStatus(model) { if case .failed = $0 { return true } else { return false } }

    #expect(model.latest == nil)          // the second source never ran
    #expect(model.canUsePowermetrics)     // and the user can try again
}

@MainActor @Test func theButtonIsOnlyOfferedWhenThereIsAFallback() {
    let without = chain([])
    let with = LivePowerModel(
        sources: [],
        fallbackSources: [FakeChipSource(items: [])],
        systemSource: FakeSystemSource(items: [], error: nil)
    )
    #expect(!without.canUsePowermetrics)
    #expect(with.canUsePowermetrics)
}
