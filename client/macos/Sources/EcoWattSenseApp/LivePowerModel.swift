import EcoWattSenseCore
import Foundation

/// One point on the chart.
struct PowerPoint: Identifiable {
    let id: Int
    let time: Date
    let totalWatts: Double
}

/// Two live sources feed this model:
/// - whole Mac power from the battery controller. No password. Starts at launch.
/// - CPU, GPU and Neural Engine from powermetrics. Needs root, so only on request.
@MainActor
final class LivePowerModel: ObservableObject {
    /// State of the powermetrics detail (CPU, GPU, Neural Engine).
    enum Status: Equatable {
        case stopped
        case waitingForPassword
        case running
        case failed(String)
    }

    @Published private(set) var status: Status = .stopped
    @Published private(set) var latest: PowerSample?
    @Published private(set) var system: SystemPowerSnapshot?
    @Published private(set) var systemError: String?
    @Published private(set) var history: [PowerPoint] = []

    /// True when the numbers are synthetic (`-demo YES`).
    let isDemo: Bool

    private let source: PowerSource
    private let systemSource: SystemPowerSource
    private let historyLimit = 300  // 5 minutes at one reading per second
    private var task: Task<Void, Never>?
    private var systemTask: Task<Void, Never>?
    private var pointCount = 0

    // Energy. Whole Mac when the battery controller works, else CPU + GPU + ANE.
    private var systemMillijoules = 0.0
    private var systemSeconds = 0.0
    private var lastSystemDate: Date?
    private var sampleMillijoules = 0.0
    private var sampleSeconds = 0.0
    private var startedAt = Date()

    init(source: PowerSource, systemSource: SystemPowerSource, isDemo: Bool = false) {
        self.source = source
        self.systemSource = systemSource
        self.isDemo = isDemo
    }

    /// Real sources, or demo sources when the app starts with `-demo YES`.
    static func make() -> LivePowerModel {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "demo") else {
            return LivePowerModel(
                source: FifoPowerSource.administratorPrompt,
                systemSource: RegistrySystemPowerSource()
            )
        }
        return LivePowerModel(
            source: DemoPowerSource(),
            systemSource: DemoSystemSource(state: demoState(defaults.string(forKey: "demoPower"))),
            isDemo: true
        )
    }

    private static func demoState(_ name: String?) -> PowerSourceState {
        switch name {
        case "charging": return .charging
        case "plugged": return .pluggedIn
        default: return .battery
        }
    }

    // MARK: - What the views read

    var canStart: Bool {
        task == nil
    }

    var hasWholeMac: Bool {
        system != nil
    }

    /// CPU, GPU, Neural Engine and the rest. Only after the user asked for the detail.
    var breakdown: PowerBreakdown? {
        guard let latest else { return nil }
        return PowerBreakdown(chips: latest, wholeMacMilliwatts: system?.systemLoadMilliwatts)
    }

    /// Energy since start in Wh, whole Mac when we have it.
    var energyWattHours: Double {
        (hasWholeMac ? systemMillijoules : sampleMillijoules) / 3_600_000
    }

    var averageWatts: Double {
        let seconds = hasWholeMac ? systemSeconds : sampleSeconds
        guard seconds > 0 else { return 0 }
        return (hasWholeMac ? systemMillijoules : sampleMillijoules) / seconds / 1000
    }

    /// The newest points that fit in `minutes`.
    func history(lastMinutes minutes: Int) -> [PowerPoint] {
        guard let end = history.last?.time else { return [] }
        let cutoff = end.addingTimeInterval(-Double(minutes) * 60)
        return history.filter { $0.time >= cutoff }
    }

    // MARK: - Whole Mac (no password)

    func startSystem() {
        guard systemTask == nil else { return }
        systemTask = Task { await consumeSystem() }
    }

    private func consumeSystem() async {
        do {
            for try await snapshot in systemSource.snapshots() {
                receive(snapshot)
            }
        } catch {
            systemError = error.localizedDescription
        }
    }

    private func receive(_ snapshot: SystemPowerSnapshot) {
        // Real time between readings. A long gap (sleep) counts as at most 5 s.
        let gap = snapshot.date.timeIntervalSince(lastSystemDate ?? snapshot.date)
        let seconds = min(max(gap, 0), 5)
        lastSystemDate = snapshot.date

        system = snapshot
        systemSeconds += seconds
        systemMillijoules += snapshot.systemLoadMilliwatts * seconds
        appendPoint(time: snapshot.date, watts: snapshot.systemLoadMilliwatts / 1000)
    }

    // MARK: - CPU, GPU, Neural Engine (needs root)

    func start() {
        guard task == nil else { return }
        status = .waitingForPassword
        task = Task { await consume() }
    }

    func stop() {
        task?.cancel()
        task = nil
        latest = nil
        status = .stopped
    }

    private func consume() async {
        do {
            for try await sample in source.samples() {
                receive(sample)
            }
        } catch {
            finish(with: .failed(error.localizedDescription))
            return
        }
        finish(with: .stopped)
    }

    /// Ignored when `stop()` already ran, so a late result cannot overwrite it.
    private func finish(with newStatus: Status) {
        guard task != nil else { return }
        task = nil
        status = newStatus
    }

    private func receive(_ sample: PowerSample) {
        status = .running
        latest = sample
        sampleSeconds += sample.elapsedSeconds
        sampleMillijoules += sample.totalMillijoules
        // Only a fallback for a Mac without a battery controller.
        guard systemError != nil else { return }
        appendPoint(
            time: startedAt.addingTimeInterval(sampleSeconds),
            watts: sample.totalMilliwatts / 1000
        )
    }

    // MARK: - Chart

    private func appendPoint(time: Date, watts: Double) {
        pointCount += 1
        let point = PowerPoint(id: pointCount, time: time, totalWatts: watts)
        history = Array((history + [point]).suffix(historyLimit))
    }
}
