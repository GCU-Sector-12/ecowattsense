import Foundation

/// Turns the ever growing energy counters into one `PowerSample` per second.
///
/// Feed it a reading every 0.125 s or so. When a second has passed since the
/// last sample, it gives the energy of that time. The counters are renewed only
/// every 0.4 s, so a window shorter than a second would be too uneven.
///
/// On macOS 27 the counters are only refreshed while powermetrics runs. A frozen
/// counter keeps counting inside, and when it is refreshed again it JUMPS by all
/// the energy of the frozen time (measured: +1775 J at once after 6 minutes). That
/// jump is not a second of power, so the window with the jump is thrown away.
/// A window in which the CPU counter did not move at all is thrown away too.
public struct EnergySampler {
    /// A new sample every time this much time has passed. 0.9 s, so that readings every
    /// 0.5 s give windows of 1.0 s, not of 1.5 s because a reading came a few ms early.
    public static let window: TimeInterval = 0.9
    /// A longer gap than this (the Mac slept) is not averaged into one sample.
    public static let longestGap: TimeInterval = 5
    /// A running counter changes about every 0.4 s. A change after a longer quiet
    /// time is a catch-up jump.
    public static let longestQuiet: TimeInterval = 1.5

    private var anchor: (time: Date, counters: EnergyCounters)?
    private var previousCPU: Double?
    private var lastMove: Date?

    public init() {}

    public mutating func ingest(_ counters: EnergyCounters, at time: Date) -> PowerSample? {
        let isCatchUp = noteMovement(of: counters, at: time)
        guard let previous = anchor, !isCatchUp else {
            anchor = (time, counters)
            return nil
        }
        let seconds = time.timeIntervalSince(previous.time)
        guard seconds >= Self.window else { return nil }

        anchor = (time, counters)
        guard seconds <= Self.longestGap else { return nil }
        let cpu = Self.difference(counters.cpu, previous.counters.cpu)
        guard cpu > 0 else { return nil }
        return PowerSample(
            elapsedSeconds: seconds,
            cpuMillijoules: cpu,
            gpuMillijoules: Self.difference(counters.gpu, previous.counters.gpu),
            aneMillijoules: Self.difference(counters.ane, previous.counters.ane),
            memoryMillijoules: Self.difference(counters.memory, previous.counters.memory),
            displayMillijoules: Self.difference(counters.display, previous.counters.display)
        )
    }

    /// True when the CPU counter just moved after being still for too long
    /// (or for the first time we see it move).
    private mutating func noteMovement(of counters: EnergyCounters, at time: Date) -> Bool {
        defer { previousCPU = counters.cpu }
        guard let previousCPU, counters.cpu != previousCPU else { return false }

        let quiet = lastMove.map { time.timeIntervalSince($0) } ?? .infinity
        lastMove = time
        return quiet > Self.longestQuiet
    }

    /// The counters only grow. A smaller number (a reset) counts as 0.
    private static func difference(_ now: Double, _ before: Double) -> Double {
        max(0, now - before)
    }
}
