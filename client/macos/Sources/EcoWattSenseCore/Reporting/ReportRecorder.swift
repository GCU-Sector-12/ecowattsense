import Foundation

public enum RecorderEvent: Sendable {
    case reading(SystemPowerSnapshot)
    /// The Mac is going to sleep. The interval so far becomes a short report.
    case willSleep
    /// The server asked for a report now.
    case reportNow
}

/// Turns the whole Mac readings into reports and puts them in the store.
///
/// The events go through one queue and are handled one by one, in order. A task for each reading
/// would not keep the order, and the sums need it.
public final class ReportRecorder: Sendable {
    private let continuation: AsyncStream<RecorderEvent>.Continuation
    private let worker: Task<Void, Never>

    /// `onReport` is called after each report is in the store.
    public init(
        deviceID: UUID,
        probe: ActivityProbe,
        store: ReportStore,
        settings: SettingsBox,
        onReport: @escaping @Sendable () -> Void
    ) {
        var queue: AsyncStream<RecorderEvent>.Continuation?
        let events = AsyncStream<RecorderEvent> { queue = $0 }
        continuation = queue!
        let core = RecorderCore(deviceID: deviceID, probe: probe, store: store, settings: settings, onReport: onReport)
        worker = Task {
            for await event in events { await core.handle(event) }
        }
    }

    public func send(_ event: RecorderEvent) {
        continuation.yield(event)
    }

    public func stop() {
        continuation.finish()
        worker.cancel()
    }
}

actor RecorderCore {
    private var accumulator = ReportAccumulator()
    private let deviceID: UUID
    private let probe: ActivityProbe
    private let store: ReportStore
    private let settings: SettingsBox
    private let onReport: @Sendable () -> Void

    init(deviceID: UUID, probe: ActivityProbe, store: ReportStore, settings: SettingsBox, onReport: @escaping @Sendable () -> Void) {
        self.deviceID = deviceID
        self.probe = probe
        self.store = store
        self.settings = settings
        self.onReport = onReport
    }

    func handle(_ event: RecorderEvent) async {
        switch event {
        case .reading(let snapshot): await reading(snapshot)
        case .willSleep: await finish(accumulator.closeForSleep())
        case .reportNow: await finish(accumulator.closeNow())
        }
    }

    private func reading(_ snapshot: SystemPowerSnapshot) async {
        let startsInterval = accumulator.intervalStart == nil
        let length = TimeInterval(settings.current.reportIntervalSeconds)
        let interval = accumulator.add(
            milliwatts: snapshot.systemLoadMilliwatts,
            batteryMilliwatts: snapshot.batteryMilliwatts,
            wallMilliwatts: snapshot.wallEstimateMilliwatts,
            onBattery: snapshot.state == .battery,
            at: snapshot.date,
            reportInterval: length
        )
        // The CPU load of the new interval is counted from here.
        if startsInterval { _ = probe.cpuPercentSinceLastCall() }
        await finish(interval)
    }

    private func finish(_ interval: ReportAccumulator.Interval?) async {
        guard let interval else { return }
        await store.append(makeReport(interval))
        onReport()
    }

    private func makeReport(_ interval: ReportAccumulator.Interval) -> Report {
        let idle = probe.idleSeconds()
        let cpu = probe.cpuPercentSinceLastCall() ?? 0
        return Report(
            deviceID: deviceID,
            timestamp: Date(timeIntervalSince1970: interval.end.timeIntervalSince1970.rounded()),
            intervalSeconds: interval.seconds,
            state: StateClassifier.state(idleSeconds: idle, settings: settings.current),
            idleSeconds: idle,
            cpuPercent: (cpu * 10).rounded() / 10,
            screenLocked: probe.screenLocked(),
            onBattery: interval.onBattery,
            // What the socket gave. On the battery that is a plain 0, never missing: a missing number
            // makes the server estimate the energy from its table.
            energyMicrojoules: interval.wallMicrojoules,
            batteryEnergyMicrojoules: interval.batteryMicrojoules,
            deviceEnergyMicrojoules: interval.deviceMicrojoules
        )
    }
}
