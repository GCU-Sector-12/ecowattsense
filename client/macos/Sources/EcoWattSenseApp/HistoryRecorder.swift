// HistoryRecorder.swift: feeds the history minute builder of Core from the whole Mac readings the app already
// gets every second, and writes each finished minute to the history folder in the files folder.
// Who uses it: AppDelegate (feeds it from `LivePowerModel.snapshotUpdates`; `close()` at quit) and
// HistoryViewModel (told through `onRowWritten` that the 24 hour views can read again).
// Rules: nothing is written in demo mode (the numbers are made up); the open minute is closed when the Mac goes to
// sleep and when the app quits; a disk error is counted and logged as a fixed word, and the feed goes on.
import AppKit
import Combine
import EcoWattSenseCore
import Foundation
import os

/// Makes the sample the builder wants from a whole Mac reading and the facts the reports use.
enum HistorySampleMaker {
    /// - Parameters:
    ///   - snapshot: The whole Mac reading. The watts are the whole Mac; on battery the battery flow is negative.
    ///   - idleSeconds: Seconds since the last key or mouse event.
    ///   - cpuPercent: The processor load since the last sample, or nil.
    ///   - settings: The thresholds that make Active, Idle or Unused from the idle seconds (the ones the reports use).
    static func sample(from snapshot: SystemPowerSnapshot, idleSeconds: Int, cpuPercent: Double?, settings: ServerSettings) -> HistorySample {
        HistorySample(
            time: snapshot.date,
            deviceWatts: snapshot.systemLoadMilliwatts / 1000,
            batteryWatts: snapshot.batteryMilliwatts / 1000,
            onBattery: snapshot.state == .battery,
            state: StateClassifier.state(idleSeconds: idleSeconds, settings: settings),
            idleSeconds: Double(idleSeconds),
            cpuPercent: cpuPercent)
    }
}

/// Owns the one minute builder and the one file writer of the run (Core asks for exactly one of each).
@MainActor
final class HistoryRecorder {
    /// Rows written, and writes that failed, since the start. Counts only.
    private(set) var rowsWritten = 0
    private(set) var writesFailed = 0

    private let isDemo: Bool
    private let probe: ActivityProbe
    private let settings: () -> ServerSettings
    private let onRowWritten: () -> Void
    private var builder = HistoryMinuteBuilder()
    private var writer: HistoryFileWriter
    private var subscriptions = Set<AnyCancellable>()
    private let log = Logger(subsystem: "uk.co.ecowattsense", category: "history")

    /// - Parameters:
    ///   - directory: The history folder (`ClientFiles.historyDirectory`).
    ///   - isDemo: True in demo mode. Nothing is fed or written then.
    ///   - probe: Where the idle seconds and the processor load come from.
    ///   - settings: The thresholds in force, asked at each sample (the server may change them).
    ///   - sleepCenter: Posts `willSleepNotification`. The open minute is closed then.
    ///   - quitCenter: Posts `willTerminateNotification`. The open minute is closed then.
    ///   - onRowWritten: Called after each row is in the file.
    init(
        directory: URL,
        isDemo: Bool,
        probe: ActivityProbe = MacActivityProbe(),
        settings: @escaping () -> ServerSettings,
        sleepCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        quitCenter: NotificationCenter = .default,
        onRowWritten: @escaping () -> Void
    ) {
        self.isDemo = isDemo
        self.probe = probe
        self.settings = settings
        self.onRowWritten = onRowWritten
        writer = HistoryFileWriter(directory: directory)
        observe(sleepCenter, NSWorkspace.willSleepNotification)
        observe(quitCenter, NSApplication.willTerminateNotification)
    }

    /// One whole Mac reading. Writes the rows this finishes (normally none, one at a minute border).
    func feed(_ snapshot: SystemPowerSnapshot) {
        guard !isDemo else { return }
        let sample = HistorySampleMaker.sample(
            from: snapshot, idleSeconds: probe.idleSeconds(), cpuPercent: probe.cpuPercentSinceLastCall(), settings: settings())
        write(builder.add(sample))
    }

    /// Writes the open minute, for sleep and for quit. Does nothing when no minute is open.
    func close() {
        guard !isDemo else { return }
        write(builder.close())
    }

    private func write(_ rows: [HistoryRow]) {
        rows.forEach(append)
    }

    private func append(_ row: HistoryRow) {
        guard (try? writer.append(row)) != nil else {
            writesFailed += 1
            log.error("history_write_failed count \(self.writesFailed)")
            return
        }
        rowsWritten += 1
        onRowWritten()
    }

    /// Closes the open minute when the notification comes. Both notifications are posted on the main thread.
    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        center.publisher(for: name)
            .sink { [weak self] _ in self?.close() }
            .store(in: &subscriptions)
    }
}
