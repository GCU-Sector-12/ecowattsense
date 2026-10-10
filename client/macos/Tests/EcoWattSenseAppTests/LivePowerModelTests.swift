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

    func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            items.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}

private let charging = SystemPowerSnapshot(
    state: .charging, systemLoadMilliwatts: 20000, batteryMilliwatts: 26000,
    adapterInputMilliwatts: 41000, adapterLossMilliwatts: 4000, batteryPercent: 95
)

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
    let model = model(system: [charging])
    model.startSystem()
    await waitForPoints(model, count: 1)

    let values = model.history.first?.values
    #expect(values?[.wholeMac] == 20)
    #expect(values?[.wall] == 45)        // 41 W from the adapter plus 4 W loss
    #expect(values?[.battery] == 26)     // positive: charging
    #expect(values?[.cpu] == nil)
}

@MainActor @Test func chipReadingsAddCpuGpuAndTheRestOfTheMac() async {
    let model = model(system: [charging], chips: [chips])
    model.startSystem()
    await waitForPoints(model, count: 1)
    model.start()
    await waitForPoints(model, count: 2)

    let values = model.history.last?.values
    #expect(values?[.cpu] == 3)
    #expect(values?[.gpu] == 0.2)
    #expect(values?[.ane] == 0)
    // 20 W for the whole Mac, minus 3.2 W for the chips.
    #expect(abs((values?[.rest] ?? 0) - 16.8) < 0.001)
}

@MainActor @Test func withoutTheWholeMacThereIsNoRestLine() async {
    let model = model(system: [], error: SystemPowerError.noBattery, chips: [chips])
    model.startSystem()
    model.start()
    await waitForPoints(model, count: 1)

    let values = model.history.first?.values
    #expect(values?[.cpu] == 3)
    #expect(values?[.rest] == nil)
    #expect(values?[.wholeMac] == nil)
}

@MainActor @Test func hidingTheDetailClearsTheLatestChipReading() async {
    let model = model(system: [charging], chips: [chips])
    model.start()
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
