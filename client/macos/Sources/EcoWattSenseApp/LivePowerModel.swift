import EcoWattSenseCore
import Foundation

/// One point on the chart.
struct PowerPoint: Identifiable {
    let id: Int
    let time: Date
    let totalWatts: Double
}

@MainActor
final class LivePowerModel: ObservableObject {
    enum Status: Equatable {
        case stopped
        case waitingForPassword
        case running
        case failed(String)
    }

    @Published private(set) var status: Status = .stopped
    @Published private(set) var latest: PowerSample?
    @Published private(set) var history: [PowerPoint] = []
    @Published private(set) var totalMillijoules = 0.0
    @Published private(set) var elapsedSeconds = 0.0
    @Published private(set) var sampleCount = 0

    /// True when the numbers are synthetic (`-demo YES`).
    let isDemo: Bool

    private let source: PowerSource
    private let historyLimit = 300  // 5 minutes at one sample per second
    private var startedAt = Date()
    private var task: Task<Void, Never>?

    init(source: PowerSource, isDemo: Bool = false) {
        self.source = source
        self.isDemo = isDemo
    }

    /// Real source, or the demo source when the app starts with `-demo YES`.
    static func make() -> LivePowerModel {
        guard UserDefaults.standard.bool(forKey: "demo") else {
            return LivePowerModel(source: FifoPowerSource.administratorPrompt)
        }
        return LivePowerModel(source: DemoPowerSource(), isDemo: true)
    }

    var canStart: Bool {
        task == nil
    }

    var energyWattHours: Double {
        totalMillijoules / 3_600_000
    }

    var averageWatts: Double {
        guard elapsedSeconds > 0 else { return 0 }
        return totalMillijoules / elapsedSeconds / 1000
    }

    /// The newest points that fit in `minutes`.
    func history(lastMinutes minutes: Int) -> [PowerPoint] {
        guard let end = history.last?.time else { return [] }
        let cutoff = end.addingTimeInterval(-Double(minutes) * 60)
        return history.filter { $0.time >= cutoff }
    }

    func start() {
        guard task == nil else { return }
        resetMeasurements()
        status = .waitingForPassword
        task = Task { await consume() }
    }

    func stop() {
        task?.cancel()
        task = nil
        status = .stopped
    }

    private func resetMeasurements() {
        latest = nil
        history = []
        totalMillijoules = 0
        elapsedSeconds = 0
        sampleCount = 0
        startedAt = Date()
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
        sampleCount += 1
        elapsedSeconds += sample.elapsedSeconds
        totalMillijoules += sample.totalMillijoules

        let point = PowerPoint(
            id: sampleCount,
            time: startedAt.addingTimeInterval(elapsedSeconds),
            totalWatts: sample.totalMilliwatts / 1000
        )
        history = Array((history + [point]).suffix(historyLimit))
    }
}
