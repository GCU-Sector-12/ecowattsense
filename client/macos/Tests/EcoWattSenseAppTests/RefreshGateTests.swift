import Combine
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private func time(_ seconds: Double) -> Date {
    Date(timeIntervalSince1970: 1_000_000 + seconds)
}

@Test func theFirstRequestIsServedAtOnce() {
    var gate = RefreshGate(interval: 1)
    #expect(gate.request(at: time(0)) == 0)
}

@Test func aSecondRequestWhileOneIsOnItsWayIsDropped() {
    var gate = RefreshGate(interval: 1)
    _ = gate.request(at: time(0))
    #expect(gate.request(at: time(0.1)) == nil)
}

@Test func afterARedrawTheNextOneWaitsForTheRestOfTheInterval() {
    var gate = RefreshGate(interval: 1)
    _ = gate.request(at: time(0))
    gate.didRefresh(at: time(0))
    let wait = gate.request(at: time(0.3))
    #expect(abs((wait ?? -1) - 0.7) < 0.0001)
}

@Test func afterTheIntervalARequestIsServedAtOnce() {
    var gate = RefreshGate(interval: 1)
    _ = gate.request(at: time(0))
    gate.didRefresh(at: time(0))
    #expect(gate.request(at: time(5)) == 0)
}

@Test func forcingSkipsTheWait() {
    var gate = RefreshGate(interval: 1)
    _ = gate.request(at: time(0))
    gate.didRefresh(at: time(0))
    #expect(gate.request(at: time(0.1), force: true) == 0)
}

// MARK: - The model

private struct ManySnapshots: SystemPowerSource {
    let count: Int

    func snapshots() -> AsyncThrowingStream<SystemPowerSnapshot, Error> {
        AsyncThrowingStream { continuation in
            for index in 0..<count {
                continuation.yield(SystemPowerSnapshot(
                    state: .battery, systemLoadMilliwatts: 10_000, batteryMilliwatts: -10_000,
                    adapterInputMilliwatts: 0, adapterLossMilliwatts: 0, batteryPercent: 80,
                    date: Date(timeIntervalSince1970: 1_000_000 + Double(index))
                ))
            }
            continuation.finish()
        }
    }
}

private struct NoChips: PowerSource {
    let arrivalDelay: TimeInterval = 0
    func samples() -> AsyncThrowingStream<PowerSample, Error> { AsyncThrowingStream { _ in } }
}

@MainActor
private func model(snapshots: Int) -> LivePowerModel {
    LivePowerModel(source: NoChips(), systemSource: ManySnapshots(count: snapshots))
}

@MainActor @Test func nothingIsRedrawnWhileNobodyLooks() async {
    let model = model(snapshots: 6)
    model.setWindowVisible(false)
    var redraws = 0
    let subscription = model.objectWillChange.sink { redraws += 1 }

    model.startSystem()
    try? await Task.sleep(nanoseconds: 300_000_000)

    #expect(model.history.count == 6)   // the data still comes in
    #expect(redraws == 0)               // but the screen is left alone
    subscription.cancel()
}

@MainActor @Test func theMenuBarStillGetsEveryReadingWhileNobodyLooks() async {
    let model = model(snapshots: 6)
    model.setWindowVisible(false)
    var signals = 0
    let subscription = model.systemUpdates.sink { signals += 1 }

    model.startSystem()
    try? await Task.sleep(nanoseconds: 300_000_000)

    #expect(signals == 6)
    subscription.cancel()
}

@MainActor @Test func sixReadingsAtOnceGiveOneRedrawNotSix() async {
    let model = model(snapshots: 6)
    var redraws = 0
    let subscription = model.objectWillChange.sink { redraws += 1 }

    model.startSystem()
    try? await Task.sleep(nanoseconds: 300_000_000)

    #expect(redraws >= 1)
    #expect(redraws <= 2)
    subscription.cancel()
}

@MainActor @Test func showingTheWindowRedrawsAtOnce() async {
    let model = model(snapshots: 3)
    model.setWindowVisible(false)
    model.startSystem()
    try? await Task.sleep(nanoseconds: 200_000_000)

    var redraws = 0
    let subscription = model.objectWillChange.sink { redraws += 1 }
    model.setWindowVisible(true)
    try? await Task.sleep(nanoseconds: 100_000_000)

    #expect(redraws == 1)
    subscription.cancel()
}
