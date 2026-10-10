import Foundation

/// One look at the SMC keys. `nil` means the key could not be read.
public struct SMCReading: Equatable, Sendable {
    public var systemWatts: Double?
    public var adapterWatts: Double?
    public var batteryMillivolts: Double?
    public var batteryMilliamps: Double?
    public var date: Date

    public init(
        systemWatts: Double?,
        adapterWatts: Double?,
        batteryMillivolts: Double?,
        batteryMilliamps: Double?,
        date: Date
    ) {
        self.systemWatts = systemWatts
        self.adapterWatts = adapterWatts
        self.batteryMillivolts = batteryMillivolts
        self.batteryMilliamps = batteryMilliamps
        self.date = date
    }
}

/// Puts the SMC keys of one moment together.
///
/// The SMC renews its keys once per tick (about 1.02 s). PSTR, the power of the
/// whole system, shows the PREVIOUS tick, while PDTR (adapter input), B0AC and
/// B0AV (battery current and voltage) already show the current one. Read as
/// they come, the numbers do not add up. Measured on a real MacBook:
///
///     on battery:   PSTR(k)          = battery power(k-1)
///     on adapter:   PDTR(k-1) - PSTR(k) = battery power(k-1)
///
/// So when PSTR changes, a new tick has started. We pair the new PSTR with the
/// other keys as they were in the poll just before, because those still hold
/// the tick that PSTR describes. All the numbers are then from the same second.
///
/// That second is not "now". The SMC publishes its numbers late. We compared
/// them with the IOReport energy counters (the source of the chip numbers),
/// polled 8 times a second while the CPU load jumped around (MacBook Pro M4 Pro,
/// macOS 27). Two runs gave 0.90 s and 0.95 s. So the date of an aligned reading
/// is the poll date minus `latency`, in the time frame of the IOReport readings.
public struct TickAligner {
    /// How long before the poll the numbers really happened. Measured on one
    /// Mac, in two runs. Tools/sync-check repeats the measurement.
    public static let latency: TimeInterval = 0.9

    /// If PSTR does not change for this long (for example it is stuck), we
    /// still give a reading, so the app does not freeze.
    public static let patience: TimeInterval = 3

    private var previous: SMCReading?
    /// When we last gave a reading, or when we started watching.
    private var quietSince: Date?

    public init() {}

    /// Returns aligned readings when a new tick was seen, else nil.
    public mutating func ingest(_ reading: SMCReading) -> LiveReadings? {
        let before = previous
        previous = reading
        guard let before else {
            quietSince = reading.date
            return nil
        }

        let isNewTick = reading.systemWatts != before.systemWatts
        let waited = reading.date.timeIntervalSince(quietSince ?? reading.date)
        guard isNewTick || waited >= Self.patience else { return nil }

        quietSince = reading.date
        return LiveReadings(
            systemWatts: reading.systemWatts,
            adapterWatts: before.adapterWatts,
            batteryMillivolts: before.batteryMillivolts,
            batteryMilliamps: before.batteryMilliamps,
            date: before.date.addingTimeInterval(-Self.latency)
        )
    }
}
