import Foundation

/// Finds the powermetrics sample that belongs to a whole Mac reading.
///
/// A powermetrics sample is the average power of the second that just ended.
/// A whole Mac reading (from the SMC) is published about 1.5 s late, and
/// `TickAligner` already moves its date back to when it really happened.
/// So the matching chip sample is the one whose interval is nearest to that
/// date. Taking the newest of each instead mixes two different seconds. On a
/// recorded run with a jumping load, "rest of the Mac" then varied by 10 W
/// instead of 4 W (see SynchronizationTests).
public struct ChipMatcher {
    /// A sample must be this close to the reading, or there is no match.
    public static let tolerance: TimeInterval = 0.6
    /// powermetrics prints a sample right after its interval ends.
    /// Measured: 0.03 s between the end of the interval and the arrival.
    public static let arrivalDelay: TimeInterval = 0.03
    private static let capacity = 8

    private struct Entry {
        let middle: Date
        let sample: PowerSample
    }

    private var recent: [Entry] = []

    public init() {}

    /// Remembers a sample. Returns the middle of its interval, which is when it really happened.
    @discardableResult
    public mutating func add(_ sample: PowerSample, arrivedAt: Date) -> Date {
        let end = arrivedAt.addingTimeInterval(-Self.arrivalDelay)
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
