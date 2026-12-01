// HistoryMinuteBuilder.swift: turns the power samples of the app into one history row per UTC minute.
// Who uses it: the part of the app that samples the power feeds every sample to `add`, and writes each row that
// comes back with `HistoryFileWriter`.
// A sample describes the time since the sample before it (the power is an average over that time), so a sample
// is weighted by the seconds it covers. A minute ends at the next UTC minute border. A gap in the samples ends the
// minute early and makes no row for the gap.
import Foundation

/// One reading of the Mac, as the app sees it. A value that is not known is nil.
public struct HistorySample: Equatable, Sendable {
    /// When the reading was taken.
    public var time: Date
    /// Power of the whole Mac in watts, or nil when the Mac has no whole-Mac reading (no battery controller).
    public var deviceWatts: Double?
    /// Power of the chip in watts, the part that is known when there is no whole-Mac reading.
    public var chipWatts: Double?
    /// Battery flow in watts, negative while discharging.
    public var batteryWatts: Double?
    /// True when the Mac runs on battery.
    public var onBattery: Bool
    /// Active, idle or unused, or nil.
    public var state: ActivityState?
    /// Seconds since the last input, or nil.
    public var idleSeconds: Double?
    /// Processor load in percent, or nil.
    public var cpuPercent: Double?

    /// Makes a sample. Only the time is needed; everything else can be unknown.
    public init(
        time: Date, deviceWatts: Double? = nil, chipWatts: Double? = nil, batteryWatts: Double? = nil,
        onBattery: Bool = false, state: ActivityState? = nil, idleSeconds: Double? = nil, cpuPercent: Double? = nil
    ) {
        self.time = time
        self.deviceWatts = deviceWatts
        self.chipWatts = chipWatts
        self.batteryWatts = batteryWatts
        self.onBattery = onBattery
        self.state = state
        self.idleSeconds = idleSeconds
        self.cpuPercent = cpuPercent
    }
}

/// Collects samples and gives a row when a UTC minute is over. The owner keeps one builder for the whole run.
///
/// - Sample after more than 3 minutes, or with the clock gone back: a gap. The open minute is closed at the last
///   good sample, the new sample starts a new minute, and the gap gets no row.
/// - A change of power source: the open minute is closed at the last sample before the change.
/// - First minute after a start: short. Its row says how many seconds it really covers.
public struct HistoryMinuteBuilder: Sendable {
    /// A sample later than this many seconds after the one before is a gap (3 minutes).
    public static let gapSeconds: TimeInterval = 180
    private static let minuteSeconds = 60

    private var last: HistorySample?
    private var open: OpenMinute?

    /// Makes an empty builder.
    public init() {}

    /// Adds a sample.
    /// - Parameter sample: The reading. A time that is not a real time is ignored. A power or load that cannot be
    ///   right (not finite, negative, above the limits of the history file) counts as unknown.
    /// - Returns: The rows that are finished by this sample, oldest first; mostly none, one at a minute border.
    public mutating func add(_ sample: HistorySample) -> [HistoryRow] {
        guard HistoryTime.isUsable(sample.time) else { return [] }
        let checked = Self.checked(sample)
        guard let previous = last, !Self.breaksRun(previous, checked) else { return restart(with: checked) }
        return advance(from: previous, to: checked)
    }

    /// Closes the open minute at the last good sample, for example when the Mac goes to sleep or the app quits.
    /// - Returns: The row of the open minute, or nothing when it covers less than one second.
    public mutating func close() -> [HistoryRow] {
        let rows = Self.list(of: open?.row(endingAt: last?.time ?? Date(timeIntervalSince1970: 0)))
        last = nil
        open = nil
        return rows
    }

    // MARK: - Steps

    /// Closes the open minute and starts a new run of minutes at this sample.
    private mutating func restart(with sample: HistorySample) -> [HistoryRow] {
        let rows = close()
        last = sample
        open = OpenMinute(start: Self.minuteStart(sample.time), onBattery: sample.onBattery)
        return rows
    }

    /// Spreads the time since the previous sample over the UTC minutes it touches.
    private mutating func advance(from previous: HistorySample, to sample: HistorySample) -> [HistoryRow] {
        var rows: [HistoryRow] = []
        let firstMinute = Self.minuteStart(previous.time)
        let lastMinute = Self.minuteStart(sample.time)
        for start in stride(from: firstMinute, through: lastMinute, by: Self.minuteSeconds) {
            rows += cover(minuteStart: start, from: previous.time, with: sample)
        }
        last = sample
        return rows
    }

    /// Adds the part of the period (from `periodStart` to the time of the sample) that lies in one UTC minute.
    /// An earlier open minute is finished first.
    private mutating func cover(minuteStart: Int, from periodStart: Date, with sample: HistorySample) -> [HistoryRow] {
        let finished = finishOpen(before: minuteStart)
        var minute = open ?? OpenMinute(start: minuteStart, onBattery: sample.onBattery)
        let from = max(periodStart.timeIntervalSince1970, Double(minuteStart))
        let to = min(sample.time.timeIntervalSince1970, Double(minuteStart + Self.minuteSeconds))
        minute.add(sample, seconds: max(0, to - from))
        open = minute
        return finished
    }

    /// Finishes the open minute when it starts before `minuteStart`; its row ends at its own border.
    private mutating func finishOpen(before minuteStart: Int) -> [HistoryRow] {
        guard let current = open, current.start < minuteStart else { return [] }
        open = nil
        return Self.list(of: current.row(endingAt: Date(timeIntervalSince1970: Double(current.start + Self.minuteSeconds))))
    }

    // MARK: - Helpers

    /// True when the new sample cannot continue the run: a gap, the clock gone back or another power source.
    private static func breaksRun(_ previous: HistorySample, _ sample: HistorySample) -> Bool {
        let elapsed = sample.time.timeIntervalSince(previous.time)
        return elapsed < 0 || elapsed > gapSeconds || sample.onBattery != previous.onBattery
    }

    /// The start of the UTC minute of a time, in whole seconds since 1970.
    private static func minuteStart(_ time: Date) -> Int {
        HistoryTime.unixSeconds(time) / minuteSeconds * minuteSeconds
    }

    /// A list of one row, or an empty list.
    private static func list(of row: HistoryRow?) -> [HistoryRow] {
        guard let row else { return [] }
        return [row]
    }

    /// The sample with every value that cannot be right replaced by unknown.
    private static func checked(_ sample: HistorySample) -> HistorySample {
        var result = sample
        result.deviceWatts = within(sample.deviceWatts, 0, 10_000)
        result.chipWatts = within(sample.chipWatts, 0, 10_000)
        result.batteryWatts = within(sample.batteryWatts, -10_000, 10_000)
        result.cpuPercent = within(sample.cpuPercent, 0, 100)
        result.idleSeconds = within(sample.idleSeconds, 0, 31_536_000)
        return result
    }

    /// The value when it is a finite number between `low` and `high`, else nil.
    private static func within(_ value: Double?, _ low: Double, _ high: Double) -> Double? {
        guard let value, value.isFinite, value >= low, value <= high else { return nil }
        return value
    }
}

/// A mean of values weighted by the seconds each one covers.
private struct Average: Sendable {
    private var sum = 0.0
    private var weight = 0.0

    /// Adds a value for `seconds`. An unknown value or no time adds nothing.
    mutating func add(_ value: Double?, seconds: Double) {
        guard let value, seconds > 0 else { return }
        sum += value * seconds
        weight += seconds
    }

    /// The mean, or nil when no value was added.
    var mean: Double? {
        weight > 0 ? sum / weight : nil
    }
}

/// The minute that is being collected.
private struct OpenMinute: Sendable {
    /// The start of the UTC minute, in seconds since 1970.
    let start: Int
    let onBattery: Bool
    private var covered = 0.0
    private var device = Average()
    private var chip = Average()
    private var battery = Average()
    private var cpu = Average()
    private var state: ActivityState?
    private var idle: Double?

    init(start: Int, onBattery: Bool) {
        self.start = start
        self.onBattery = onBattery
    }

    /// Adds a sample for the `seconds` of the period that fall in this minute. The state and the idle seconds are
    /// those of the newest sample, so they describe the end of the minute.
    mutating func add(_ sample: HistorySample, seconds: Double) {
        covered += seconds
        device.add(sample.deviceWatts, seconds: seconds)
        chip.add(sample.chipWatts, seconds: seconds)
        battery.add(sample.batteryWatts, seconds: seconds)
        cpu.add(sample.cpuPercent, seconds: seconds)
        state = sample.state
        idle = sample.idleSeconds
    }

    /// The row of this minute.
    /// - Parameter end: The end of the row: the minute border, or the last good sample when a gap closes the minute.
    /// - Returns: The row, or nil when the minute covers less than one second (the Windows side drops those too).
    ///   With a whole-Mac power the level is `L1` and the measured power is the same value; without it the device
    ///   power stays empty, the measured power is the chip power and the level is `L4`.
    func row(endingAt end: Date) -> HistoryRow? {
        let seconds = Int(covered.rounded())
        guard seconds >= 1 else { return nil }
        let measured = device.mean ?? chip.mean
        return HistoryRow(
            endUTC: Date(timeIntervalSince1970: Double(HistoryTime.unixSeconds(end))), seconds: seconds,
            onBattery: onBattery, state: state, idleSeconds: idle, cpuPercent: cpu.mean, deviceW: device.mean,
            measuredW: measured, batteryW: battery.mean, level: Self.level(hasDevice: device.mean != nil, hasMeasured: measured != nil))
    }

    /// `L1` when the whole Mac was read, `L4` for the measured part only, nil when nothing is known.
    private static func level(hasDevice: Bool, hasMeasured: Bool) -> String? {
        guard !hasDevice else { return "L1" }
        return hasMeasured ? "L4" : nil
    }
}
