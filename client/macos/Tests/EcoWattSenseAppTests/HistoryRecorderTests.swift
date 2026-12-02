// HistoryRecorderTests.swift: the rule that feeds the history minute builder. What a sample holds, no feed in
// demo mode, a row for each finished minute, the open minute closed at sleep and at quit, a failing disk.
// Every test writes into its own temporary folder and removes it.
import AppKit
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let base = Date(timeIntervalSince1970: 1_794_564_000)  // 2026-11-14T10:00:00Z, on a minute border

private func snapshot(_ seconds: Double, watts: Double = 10, state: PowerSourceState = .pluggedIn) -> SystemPowerSnapshot {
    SystemPowerSnapshot(
        state: state, systemLoadMilliwatts: watts * 1000, batteryMilliwatts: state == .battery ? -watts * 1000 : 0,
        adapterInputMilliwatts: state == .battery ? 0 : watts * 1000, adapterLossMilliwatts: 0, batteryPercent: 80,
        date: base.addingTimeInterval(seconds))
}

private struct FixedProbe: ActivityProbe {
    var idle = 5
    var cpu: Double? = 12.5
    func idleSeconds() -> Int { idle }
    func screenLocked() -> Bool { false }
    func cpuPercentSinceLastCall() -> Double? { cpu }
}

private func makeFolder() -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ews-history-\(UUID().uuidString)", isDirectory: true)
    TestCleanup.rememberFolder(folder.path)
    return folder
}

private func readRows(_ folder: URL, at seconds: Double) -> HistoryReadResult {
    HistoryReader.read(directory: folder, now: base.addingTimeInterval(seconds))
}

@MainActor
private final class Counter {
    var value = 0
}

// MARK: - What a sample holds

@Test func aSampleHoldsThePowerTheStateTheIdleSecondsAndTheProcessorLoad() {
    let reading = snapshot(7, watts: 12.5, state: .battery)
    let sample = HistorySampleMaker.sample(from: reading, idleSeconds: 5, cpuPercent: 33, settings: .standard)
    #expect(sample.time == reading.date)
    #expect(sample.deviceWatts == 12.5)
    #expect(sample.batteryWatts == -12.5)
    #expect(sample.onBattery)
    #expect(sample.state == .active)
    #expect(sample.idleSeconds == 5)
    #expect(sample.cpuPercent == 33)
    #expect(sample.chipWatts == nil)
}

@Test func theStateFollowsTheIdleThresholdsOfTheSettings() {
    func state(_ idle: Int) -> ActivityState? {
        HistorySampleMaker.sample(from: snapshot(0), idleSeconds: idle, cpuPercent: nil, settings: .standard).state
    }
    #expect(state(0) == .active)
    #expect(state(599) == .active)
    #expect(state(600) == .idle)
    #expect(state(3599) == .idle)
    #expect(state(3600) == .unused)
}

@Test func chargingAndPluggedInAreNotOnBattery() {
    for power in [PowerSourceState.charging, .pluggedIn] {
        let sample = HistorySampleMaker.sample(from: snapshot(0, state: power), idleSeconds: 0, cpuPercent: nil, settings: .standard)
        #expect(!sample.onBattery)
    }
}

// MARK: - The recorder

@MainActor
private func makeRecorder(
    _ folder: URL, isDemo: Bool = false, center: NotificationCenter = NotificationCenter(), written: Counter = Counter()
) -> HistoryRecorder {
    HistoryRecorder(
        directory: folder, isDemo: isDemo, probe: FixedProbe(), settings: { .standard },
        sleepCenter: center, quitCenter: center, onRowWritten: { written.value += 1 })
}

@MainActor @Test func everyFinishedMinuteBecomesARowInTheDayFile() {
    let folder = makeFolder()
    let written = Counter()
    let recorder = makeRecorder(folder, written: written)
    for second in 0...130 { recorder.feed(snapshot(Double(second))) }
    #expect(recorder.rowsWritten == 2)
    #expect(written.value == 2)
    let result = readRows(folder, at: 130)
    #expect(result.rows.count == 2)
    #expect(result.badRows == 0)
    #expect(result.rows[0].deviceW == 10)
    #expect(result.rows[0].state == .active)
    #expect(result.rows[0].cpuPercent == 12.5)
    #expect(result.rows[0].level == "L1")
    try? FileManager.default.removeItem(at: folder)
}

@MainActor @Test func theDemoModeNeverWritesAnything() {
    let folder = makeFolder()
    let recorder = makeRecorder(folder, isDemo: true)
    for second in 0...130 { recorder.feed(snapshot(Double(second))) }
    recorder.close()
    #expect(recorder.rowsWritten == 0)
    #expect(!FileManager.default.fileExists(atPath: folder.path))
}

@MainActor @Test func closeWritesTheOpenMinuteOnceAndOnlyOnce() {
    let folder = makeFolder()
    let recorder = makeRecorder(folder)
    for second in 0...30 { recorder.feed(snapshot(Double(second))) }
    #expect(recorder.rowsWritten == 0)
    recorder.close()
    #expect(recorder.rowsWritten == 1)
    recorder.close()
    #expect(recorder.rowsWritten == 1)
    let rows = readRows(folder, at: 40).rows
    #expect(rows.count == 1)
    #expect(rows[0].seconds == 30)
    try? FileManager.default.removeItem(at: folder)
}

@MainActor @Test func goingToSleepInTheMiddleOfAMinuteWritesAShortRowAndTheGapGetsNone() {
    let folder = makeFolder()
    let center = NotificationCenter()
    let recorder = makeRecorder(folder, center: center)
    for second in 0...30 { recorder.feed(snapshot(Double(second))) }
    center.post(name: NSWorkspace.willSleepNotification, object: nil)
    #expect(recorder.rowsWritten == 1)
    for second in 500...520 { recorder.feed(snapshot(Double(second))) }
    #expect(recorder.rowsWritten == 1)
    let rows = readRows(folder, at: 530).rows
    #expect(rows.count == 1)
    #expect(rows[0].seconds == 30)
    try? FileManager.default.removeItem(at: folder)
}

@MainActor @Test func quittingTheAppWritesTheOpenMinute() {
    let folder = makeFolder()
    let center = NotificationCenter()
    let recorder = makeRecorder(folder, center: center)
    for second in 0...20 { recorder.feed(snapshot(Double(second))) }
    center.post(name: NSApplication.willTerminateNotification, object: nil)
    #expect(recorder.rowsWritten == 1)
    try? FileManager.default.removeItem(at: folder)
}

@MainActor @Test func aDiskThatCannotBeWrittenIsCountedAndTheFeedGoesOn() throws {
    let folder = makeFolder()
    // A plain file where the folder must be: the history folder cannot be made.
    try Data("x".utf8).write(to: folder, options: .atomic)
    let written = Counter()
    let recorder = makeRecorder(folder.appendingPathComponent("history"), written: written)
    for second in 0...130 { recorder.feed(snapshot(Double(second))) }
    #expect(recorder.rowsWritten == 0)
    #expect(recorder.writesFailed == 2)
    #expect(written.value == 0)
    try? FileManager.default.removeItem(at: folder)
}
