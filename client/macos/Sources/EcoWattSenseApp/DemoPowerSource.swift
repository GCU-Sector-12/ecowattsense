import EcoWattSenseCore
import Foundation

/// Synthetic data for looking at the UI without root. NOT a measurement.
/// Start the app with `-demo YES` to use it.
struct DemoPowerSource: PowerSource {
    private static let backlog = 90

    func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                // Some history at once, so the chart is not empty.
                (0..<Self.backlog).forEach { continuation.yield(Self.sample(at: Double($0))) }
                var tick = Double(Self.backlog)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continuation.yield(Self.sample(at: tick))
                    tick += 1
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func sample(at tick: Double) -> PowerSample {
        PowerSample(
            elapsedSeconds: 1,
            cpuMillijoules: 3000 + 900 * sin(tick / 7) + 250 * sin(tick * 1.7),
            gpuMillijoules: 140 + 40 * sin(tick / 11),
            aneMillijoules: 0
        )
    }
}
