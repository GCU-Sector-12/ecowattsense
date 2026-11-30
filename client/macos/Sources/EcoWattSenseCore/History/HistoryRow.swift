// HistoryRow.swift: one minute of the 24 hour history, the same fields as one line of the Windows history file
// (SPEC section 7 of the energy suite). Made by HistoryMinuteBuilder, written by HistoryFileWriter, read back by
// HistoryReader and summed by HistorySummary. An empty (nil) value means "unknown", never zero.
import Foundation

/// One history row. The file form of a row is made and read by `HistoryRowFormat`.
public struct HistoryRow: Equatable, Sendable {
    /// The end of the minute, UTC. The file keeps whole seconds.
    public var endUTC: Date
    /// How many seconds the row covers: 60 for a full minute, less for the first minute or one cut by a gap.
    public var seconds: Int
    /// True when the Mac ran on battery during the row.
    public var onBattery: Bool
    /// Active, idle or unused at the end of the minute, or nil when unknown.
    public var state: ActivityState?
    /// Seconds since the last input at the end of the minute, or nil.
    public var idleSeconds: Double?
    /// Average processor load, 0 to 100, or nil.
    public var cpuPercent: Double?
    /// Average power of the whole Mac in watts, or nil when the Mac has no whole-Mac reading.
    public var deviceW: Double?
    /// The part of the power that was read from hardware: the whole-Mac power, or the chip power when that is all there is.
    public var measuredW: Double?
    /// Average battery flow in watts, negative while the battery discharges, or nil.
    public var batteryW: Double?
    /// The measurement level word, `L1` (whole Mac read) or `L4` (measured part only), or nil when nothing is known.
    public var level: String?

    /// Makes a row. Every value except the time, the length and the power source can be left out (unknown).
    public init(
        endUTC: Date, seconds: Int, onBattery: Bool, state: ActivityState? = nil, idleSeconds: Double? = nil,
        cpuPercent: Double? = nil, deviceW: Double? = nil, measuredW: Double? = nil, batteryW: Double? = nil,
        level: String? = nil
    ) {
        self.endUTC = endUTC
        self.seconds = seconds
        self.onBattery = onBattery
        self.state = state
        self.idleSeconds = idleSeconds
        self.cpuPercent = cpuPercent
        self.deviceW = deviceW
        self.measuredW = measuredW
        self.batteryW = batteryW
        self.level = level
    }
}
