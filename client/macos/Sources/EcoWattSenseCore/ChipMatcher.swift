import Foundation

/// Finds the powermetrics sample that belongs to a whole Mac reading.
///
/// A powermetrics sample is the average power of the second that just ended.
/// A whole Mac reading (from the SMC) is published about 1.5 s late, and
/// `TickAligner` already moves its date back to when it really happened.
/// So the matching chip sample is the one whose interval is nearest to that
/// date. With powermetrics, taking the newest of each instead mixes two
/// different seconds. On a recorded run with a jumping load, "rest of the Mac"
/// then varied by 10.6 W instead of 4.7 W (see SynchronizationTests). With the
/// IOReport counters the newest sample already is the matching one (the SMC is
/// 0.9 s late), so both ways give the same result.
public struct ChipMatcher {
    /// A sample must be this close to the reading, or there is no match.
    public static let tolerance: TimeInterval = 0.6
    /// For powermetrics. Measured against the SMC, the interval of a powermetrics sample
    /// ends about 0.57 s AFTER the sample arrives, in the time frame of the IOReport
    /// readings that the SMC delay (`TickAligner.latency`) is measured in. A negative delay.
    /// Less certain than the IOReport frame: another measurement put it at 0.12 s.
    public static let powermetricsDelay: TimeInterval = -0.57
    private static let capacity = 8

    private struct Entry {
        let middle: Date
        let sample: PowerSample
    }

    private var recent: [Entry] = []

    public init() {}

    /// Remembers a sample. `arrivalDelay` is how long after the end of its interval
    /// it arrived (0 for IOReport, which we read ourselves). Returns the middle of
    /// its interval, which is when it really happened.
    @discardableResult
    public mutating func add(_ sample: PowerSample, arrivedAt: Date, arrivalDelay: TimeInterval) -> Date {
        let end = arrivedAt.addingTimeInterval(-arrivalDelay)
        let middle = end.addingTimeInterval(-sample.elapsedSeconds / 2)
        recent = Array((recent + [Entry(middle: middle, sample: sample)]).suffix(Self.capacity))
        return middle
    }

    /// The remembered sample nearest to `moment`, if it is close enough.
    public func match(_ moment: Date) -> PowerSample? {
        let nearest = recent.min { distance($0, moment) < distance($1, moment) }
        guard let nearest, distance(nearest, moment) <= Self.tolerance else { return nil }
        return nearest.sample
    }

    private func distance(_ entry: Entry, _ moment: Date) -> TimeInterval {
        abs(entry.middle.timeIntervalSince(moment))
    }
}
