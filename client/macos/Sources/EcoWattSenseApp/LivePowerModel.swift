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

    private let source: PowerSource
    private let historyLimit = 120
    private var task: Task<Void, Never>?

    init(source: PowerSource = FifoPowerSource.administratorPrompt) {
        self.source = source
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

    var chartMaxWatts: Double {
        let peak = history.map(\.totalWatts).max() ?? 0
        return max(5, (peak * 1.2).rounded(.up))
    }

    func start() {
        guard task == nil else { return }
        status = .waitingForPassword
        task = Task { await consume() }
    }

    func stop() {
        task?.cancel()
        task = nil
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
        sampleCount += 1
        elapsedSeconds += sample.elapsedSeconds
        totalMillijoules += sample.totalMillijoules

        let point = PowerPoint(
            id: sampleCount, time: Date(), totalWatts: sample.totalMilliwatts / 1000
        )
        history = Array((history + [point]).suffix(historyLimit))
    }
}
