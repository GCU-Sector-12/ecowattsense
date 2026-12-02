import EcoWattSenseCore
import Foundation

/// Synthetic whole Mac power for looking at the UI. NOT a measurement.
/// `-demo YES` turns it on. `-demoPower battery|charging|plugged` picks the state.
struct DemoSystemSource: SystemPowerSource {
    let state: PowerSourceState
    private static let backlog = 90

    func snapshots() -> AsyncThrowingStream<SystemPowerSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let start = Date().addingTimeInterval(-Double(Self.backlog))
                // Some history at once, with dates in the past, so the chart is not empty.
                (0..<Self.backlog).forEach {
                    let date = start.addingTimeInterval(Double($0))
                    continuation.yield(Self.snapshot(at: Double($0), date: date, state: state))
                }
                var tick = Double(Self.backlog)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continuation.yield(Self.snapshot(at: tick, date: Date(), state: state))
                    tick += 1
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Chips from the CPU/GPU demo, plus about 9 W for display, memory and the rest.
    static func snapshot(at tick: Double, date: Date, state: PowerSourceState) -> SystemPowerSnapshot {
        let load = DemoPowerSource.sample(at: tick).totalMilliwatts + 9000 + 700 * sin(tick / 5)
        switch state {
        case .battery:
            return SystemPowerSnapshot(
                state: state, systemLoadMilliwatts: load, batteryMilliwatts: -load / 0.85,
                adapterInputMilliwatts: 0, adapterLossMilliwatts: 0,
                batteryPercent: 87, minutesRemaining: 232, date: date
            )
        case .charging:
            let input = load + 14000
            return SystemPowerSnapshot(
                state: state, systemLoadMilliwatts: load, batteryMilliwatts: 14000,
                adapterInputMilliwatts: input, adapterLossMilliwatts: input * 0.08,
                batteryPercent: 64, adapterRatedWatts: 96, minutesToFull: 72, date: date
            )
        case .pluggedIn:
            return SystemPowerSnapshot(
                state: state, systemLoadMilliwatts: load, batteryMilliwatts: 0,
                adapterInputMilliwatts: load, adapterLossMilliwatts: load * 0.08,
                batteryPercent: 100, adapterRatedWatts: 96, date: date
            )
        }
    }
}
