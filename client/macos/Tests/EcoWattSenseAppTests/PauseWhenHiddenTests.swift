import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

/// Counts how often the source was started and ended.
private final class Probe: @unchecked Sendable {
    private let lock = NSLock()
    private var startCount = 0
    private var endCount = 0

    var starts: Int { lock.withLock { startCount } }
    var ends: Int { lock.withLock { endCount } }
    func started() { lock.withLock { startCount += 1 } }
    func ended() { lock.withLock { endCount += 1 } }
}

/// A source that never finishes, like the real one.
private struct EndlessSource: PowerSource {
    let probe: Probe
    let arrivalDelay: TimeInterval = 0

    func samples() -> AsyncThrowingStream<PowerSample, Error> {
        probe.started()
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in probe.ended() }
        }
    }
}

private struct SilentSystem: SystemPowerSource {
    func snapshots() -> AsyncThrowingStream<SystemPowerSnapshot, Error> { AsyncThrowingStream { _ in } }
}

@MainActor
private func model(_ probe: Probe, fallback: Bool = false) -> LivePowerModel {
    LivePowerModel(
        sources: fallback ? [] : [EndlessSource(probe: probe)],
        fallbackSources: fallback ? [EndlessSource(probe: probe)] : [],
        systemSource: SilentSystem()
    )
}

private func settle() async {
    try? await Task.sleep(nanoseconds: 100_000_000)
}

@MainActor @Test func hidingTheWindowStopsTheChipDetail() async {
    let probe = Probe()
    let model = model(probe)
    model.startChips()
    await settle()
    #expect(probe.starts == 1)

    model.setWindowVisible(false)
    await settle()
    #expect(probe.ends == 1)       // the source was ended: the root powermetrics goes with it
    #expect(model.status == .stopped)
}

@MainActor @Test func showingTheWindowStartsItAgain() async {
    let probe = Probe()
    let model = model(probe)
    model.startChips()
    model.setWindowVisible(false)
    await settle()

    model.setWindowVisible(true)
    await settle()
    #expect(probe.starts == 2)
    #expect(model.status == .starting)
}

@MainActor @Test func theMenuBarWindowCountsAsLooking() async {
    let probe = Probe()
    let model = model(probe)
    model.startChips()
    model.setWindowVisible(false)
    await settle()

    model.setPopoverShown(true)
    await settle()
    #expect(probe.starts == 2)

    model.setPopoverShown(false)
    await settle()
    #expect(probe.ends == 2)
}

@MainActor @Test func withTheSettingOffNothingIsPaused() async {
    let probe = Probe()
    let model = model(probe)
    model.pausesWhenHidden = false
    model.startChips()
    model.setWindowVisible(false)
    await settle()
    #expect(probe.ends == 0)
}

@MainActor @Test func turningTheSettingOffWhilePausedStartsItAgain() async {
    let probe = Probe()
    let model = model(probe)
    model.startChips()
    model.setWindowVisible(false)
    await settle()
    #expect(probe.ends == 1)

    model.pausesWhenHidden = false
    await settle()
    #expect(probe.starts == 2)
}

@MainActor @Test func thePasswordDialogIsNeverPaused() async {
    let probe = Probe()
    let model = model(probe, fallback: true)
    model.startChipsWithPassword()
    await settle()

    model.setWindowVisible(false)
    await settle()
    #expect(probe.ends == 0)       // it could not be answered again by itself
}

@MainActor @Test func hidingTwiceDoesNotStopTwice() async {
    let probe = Probe()
    let model = model(probe)
    model.startChips()
    await settle()
    model.setWindowVisible(false)
    model.setWindowVisible(false)
    await settle()
    #expect(probe.ends == 1)
}

@MainActor @Test func aStoppedChipDetailStaysStoppedWhenTheWindowShows() async {
    let probe = Probe()
    let model = model(probe)
    model.startChips()
    await settle()
    model.stop()                    // the user's own stop
    model.setWindowVisible(false)
    model.setWindowVisible(true)
    await settle()
    #expect(probe.starts == 1)
}
