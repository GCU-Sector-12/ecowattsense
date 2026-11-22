import Foundation

/// Adds up the power readings of one report interval. No clock, no file, no network: it only
/// does the sums, so it is easy to test.
///
/// The interval starts with the first reading and ends with the first reading that is at least
/// `reportInterval` seconds later. Its length is what really passed, so a shorter interval
/// (sleep, "report now") is still right.
public struct ReportAccumulator: Sendable {
    /// One finished interval.
    public struct Interval: Equatable, Sendable {
        public let start: Date
        public let end: Date
        public let seconds: Int
        /// Energy the Mac used for its own work (the whole Mac power), from the grid or the battery.
        public let deviceMicrojoules: Int64
        /// Energy that went into the battery (above 0) or came out of it (below 0).
        public let batteryMicrojoules: Int64
        /// Estimate of the energy taken from the wall socket. 0 on the battery. This is what is billed.
        public let wallMicrojoules: Int64
        /// True when the last reading of the interval was taken on the battery.
        public let onBattery: Bool
    }

    /// A longer pause between two readings counts as this much. Sleep must not add energy.
    public static let longestGap: TimeInterval = 5

    public private(set) var intervalStart: Date?
    private var lastDate: Date?
    private var millijoules = 0.0
    private var batteryMillijoules = 0.0
    private var wallMillijoules = 0.0
    private var lastOnBattery = false

    public init() {}

    /// Adds one reading. Returns the interval when it is complete.
    /// `milliwatts` is the whole Mac. The battery power is signed, the wall power is an estimate.
    public mutating func add(
        milliwatts: Double,
        batteryMilliwatts: Double = 0,
        wallMilliwatts: Double = 0,
        onBattery: Bool = false,
        at date: Date,
        reportInterval: TimeInterval
    ) -> Interval? {
        guard let start = intervalStart, let last = lastDate else {
            begin(at: date)
            return nil
        }
        let gap = min(max(date.timeIntervalSince(last), 0), Self.longestGap)
        millijoules += max(milliwatts, 0) * gap
        batteryMillijoules += batteryMilliwatts * gap
        wallMillijoules += max(wallMilliwatts, 0) * gap
        lastDate = date
        lastOnBattery = onBattery
        guard date.timeIntervalSince(start) >= reportInterval else { return nil }
        return finish(restart: true)
    }

    /// The Mac goes to sleep. What was measured so far is a short report, and the next reading
    /// starts a new interval.
    public mutating func closeForSleep() -> Interval? {
        finish(restart: false)
    }

    /// "Report now": ends the interval at the last reading and starts the next one there.
    public mutating func closeNow() -> Interval? {
        finish(restart: true)
    }

    private mutating func begin(at date: Date) {
        intervalStart = date
        lastDate = date
        millijoules = 0
        batteryMillijoules = 0
        wallMillijoules = 0
    }

    private mutating func finish(restart: Bool) -> Interval? {
        guard let start = intervalStart, let end = lastDate else { return nil }
        let seconds = Int(end.timeIntervalSince(start).rounded())
        let interval = Interval(
            start: start, end: end, seconds: seconds,
            deviceMicrojoules: Int64((millijoules * 1000).rounded()),
            batteryMicrojoules: Int64((batteryMillijoules * 1000).rounded()),
            wallMicrojoules: Int64((wallMillijoules * 1000).rounded()),
            onBattery: lastOnBattery
        )
        guard restart else {
            intervalStart = nil
            lastDate = nil
            millijoules = 0
            batteryMillijoules = 0
            wallMillijoules = 0
            return seconds >= 1 ? interval : nil
        }
        begin(at: end)
        return seconds >= 1 ? interval : nil
    }
}

/// Which state a number of idle seconds means. The thresholds come from the server.
public enum StateClassifier {
    public static func state(idleSeconds: Int, settings: ServerSettings) -> ActivityState {
        if idleSeconds >= settings.unusedThresholdSeconds { return .unused }
        if idleSeconds >= settings.idleThresholdSeconds { return .idle }
        return .active
    }
}
