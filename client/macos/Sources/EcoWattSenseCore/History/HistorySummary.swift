// HistorySummary.swift: the numbers the main window shows from the history rows: power now, energy today and the
// energy by state of the last 24 hours.
// Who uses it: the main window, with the rows from HistoryReader. The rules are those of the Windows
// HistorySummary.cs and DonutGeometry.cs. No data is "unknown" (nil), never 0 kWh. Pure code, no clock and no files.
import Foundation

/// Power now: the watts and whether they are the measured part only.
public struct PowerReading: Equatable, Sendable {
    /// Power of the whole Mac, else the measured part of the newest row, or nil when unknown.
    public let watts: Double?
    /// True when the whole-Mac power was empty and `watts` is the measured part (chip) only.
    public let measuredOnly: Bool
}

/// Energy today: the kWh and whether a part of it is the measured part only.
public struct TodayEnergy: Equatable, Sendable {
    /// The energy, or nil when no row of today has a value.
    public let kwh: Double?
    /// True when at least one counted row had no whole-Mac power and counted with the measured part.
    public let includesMeasuredOnly: Bool
}

/// The energy of one state of the last 24 hours.
public struct StateEnergy: Equatable, Sendable {
    /// The state.
    public let state: ActivityState
    /// The energy in kWh.
    public let kwh: Double
    /// The share of the total, 0 to 100. 0 for every state when there is no data.
    public let percent: Double
}

/// The energy by state: always three entries in the order active, idle, unused.
public struct StateEnergyBreakdown: Equatable, Sendable {
    /// False when no row counted or the total is 0.
    public let hasData: Bool
    /// The total in kWh.
    public let totalKwh: Double
    /// Active, idle and unused, in this order.
    public let slices: [StateEnergy]
}

/// Sums and picks values from history rows.
public enum HistorySummary {
    /// A newest row that ended this many seconds ago or more is stale: nothing is being written (3 minutes).
    public static let freshSeconds: TimeInterval = 180
    fileprivate static let stateOrder: [ActivityState] = [.active, .idle, .unused]
    fileprivate static let wattSecondsPerKwh = 3_600_000.0
    private static let dayLength: TimeInterval = 86_400

    /// Power now: the whole-Mac power of the newest row; when that is empty, its measured part (flagged).
    /// - Parameters:
    ///   - rows: Rows in any order.
    ///   - now: The current time.
    /// - Returns: Unknown (nil watts) when there are no rows, the newest row ended 3 minutes ago or more, or it has no value.
    public static func powerNow(rows: [HistoryRow], now: Date) -> PowerReading {
        let unknown = PowerReading(watts: nil, measuredOnly: false)
        guard let newest = rows.max(by: { $0.endUTC < $1.endUTC }) else { return unknown }
        guard now.timeIntervalSince(newest.endUTC) < freshSeconds else { return unknown }
        guard newest.deviceW == nil else { return PowerReading(watts: newest.deviceW, measuredOnly: false) }
        return PowerReading(watts: newest.measuredW, measuredOnly: newest.measuredW != nil)
    }

    /// Energy today in kWh: watts times seconds of the rows that ended on the day of `now` in the given time zone.
    /// A row with no whole-Mac power counts with its measured part. A row with no value, or a value that cannot be
    /// right, is left out.
    /// - Parameters:
    ///   - rows: Rows in any order.
    ///   - now: The current time.
    ///   - timeZone: The local time zone, which says where the day ends.
    /// - Returns: The kWh (nil when no row of today has a value) and whether a measured-only row was counted.
    public static func energyToday(rows: [HistoryRow], now: Date, timeZone: TimeZone = .current) -> TodayEnergy {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var tally = DayTally()
        for row in rows {
            tally.add(row, today: now, calendar: calendar)
        }
        return TodayEnergy(kwh: tally.kwh, includesMeasuredOnly: tally.measuredOnlyRows > 0)
    }

    /// The energy by state of the last 24 hours (the donut). Only rows with a whole-Mac power and a state count,
    /// and only rows that ended less than 24 hours ago.
    /// - Parameters:
    ///   - rows: Rows in any order.
    ///   - now: The current time.
    /// - Returns: Three entries, active, idle, unused. Without usable rows `hasData` is false and every entry is 0.
    public static func energyByState(rows: [HistoryRow], now: Date) -> StateEnergyBreakdown {
        let start = now.addingTimeInterval(-dayLength)
        var tally = StateTally()
        for row in rows {
            tally.add(row, after: start)
        }
        return tally.breakdown()
    }

    /// The watts a row counts with: the whole-Mac power, else the measured part. Nil when none, not finite or negative.
    fileprivate static func countedWatts(_ row: HistoryRow) -> Double? {
        guard let watts = row.deviceW ?? row.measuredW, watts.isFinite, watts >= 0 else { return nil }
        return watts
    }

    /// Kilowatt hours of a power over some seconds.
    fileprivate static func kwh(watts: Double, seconds: Int) -> Double {
        watts * Double(seconds) / wattSecondsPerKwh
    }
}

/// Collects the watt seconds of one day.
private struct DayTally: Sendable {
    private var wattSeconds = 0.0
    private var used = 0
    private(set) var measuredOnlyRows = 0

    /// Adds the row when it ended on the day of `today` and has a value.
    mutating func add(_ row: HistoryRow, today: Date, calendar: Calendar) {
        guard let watts = HistorySummary.countedWatts(row) else { return }
        guard calendar.isDate(row.endUTC, inSameDayAs: today) else { return }
        wattSeconds += watts * Double(row.seconds)
        used += 1
        measuredOnlyRows += row.deviceW == nil ? 1 : 0
    }

    /// The kWh, or nil when nothing was added.
    var kwh: Double? {
        used == 0 ? nil : wattSeconds / HistorySummary.wattSecondsPerKwh
    }
}

/// Collects the kWh of the three states.
private struct StateTally: Sendable {
    private var kwh = [0.0, 0.0, 0.0]

    /// Adds the row when it ended after `start`, has a state and a whole-Mac power that is finite and not negative.
    mutating func add(_ row: HistoryRow, after start: Date) {
        guard row.endUTC > start, let state = row.state else { return }
        guard let watts = row.deviceW, watts.isFinite, watts >= 0 else { return }
        kwh[HistorySummary.stateOrder.firstIndex(of: state) ?? 0] += HistorySummary.kwh(watts: watts, seconds: row.seconds)
    }

    /// The three entries and the total.
    func breakdown() -> StateEnergyBreakdown {
        let total = kwh.reduce(0, +)
        let slices = HistorySummary.stateOrder.indices.map { slice(at: $0, total: total) }
        return StateEnergyBreakdown(hasData: total > 0, totalKwh: total, slices: slices)
    }

    /// One entry: the energy and its share of the total.
    private func slice(at index: Int, total: Double) -> StateEnergy {
        let percent = total > 0 ? kwh[index] / total * 100 : 0
        return StateEnergy(state: HistorySummary.stateOrder[index], kwh: kwh[index], percent: percent)
    }
}
