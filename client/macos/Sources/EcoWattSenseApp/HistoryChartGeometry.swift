// HistoryChartGeometry.swift: the pure geometry of the 24 hour chart. Rows in, line pieces, bands and
// labels out (same rules as the Windows ChartGeometry.cs and the margins of HistoryChart.cs).
// X is in minute slots (0 to 1440), Y is in watts. `HistoryChartFrame` scales both to points of the view.
// Used by HistoryViewModel (builds the layout once per data change) and HistoryChartView (draws it).
import EcoWattSenseCore
import Foundation

/// A point of the line: X in slots, Y in watts.
struct ChartPoint: Equatable {
    let x: Double
    let y: Double
}

/// A band: starts at X slots and is `width` slots wide. `state` is 0, 1 or 2 for the state band (1 for battery).
struct ChartRect: Equatable {
    let x: Double
    let width: Double
    let state: Int
}

/// A label of the time axis at X slots.
struct ChartTick: Equatable {
    let x: Double
    let label: String
}

/// Everything the chart view needs for one picture of the data.
struct HistoryChartLayout: Equatable {
    /// Line pieces. A missing minute or an empty value ends a piece.
    var segments: [[ChartPoint]] = []
    /// Pieces of minutes with no whole-Mac power but a measured part (drawn dashed).
    var measuredSegments: [[ChartPoint]] = []
    /// Runs of minutes on battery.
    var batteryRects: [ChartRect] = []
    /// Runs of the same state (state 0 Unused, 1 Idle, 2 Active).
    var stateRects: [ChartRect] = []
    /// Top of the watt axis. The axis starts at 0.
    var axisMax = HistoryChartGeometry.defaultAxisMax
    /// The watts of the axis labels: 0, half of the maximum, the maximum.
    var wattTicks: [Double] = []
    /// Labels every 3 hours of local time.
    var hourTicks: [ChartTick] = []
}

enum HistoryChartGeometry {
    /// Minute slots of the window (24 hours).
    static let slotCount = 1440
    /// The axis maximum when no row has a value.
    static let defaultAxisMax = 10.0
    private static let minuteSeconds = 60.0

    /// Builds the layout. The window is the 1440 minutes ending with the minute of `now`. A row goes into the slot
    /// of its end time; of two rows in one slot the later in the list wins.
    /// - Parameters:
    ///   - rows: The rows, oldest first.
    ///   - now: The current time, the right edge of the chart.
    ///   - timeZone: The zone of the hour labels.
    static func build(rows: [HistoryRow], now: Date, timeZone: TimeZone) -> HistoryChartLayout {
        let start = windowStart(now)
        var slots = [HistoryRow?](repeating: nil, count: slotCount)
        for row in rows {
            place(row, in: &slots, start: start)
        }
        var layout = HistoryChartLayout()
        fill(&layout, from: slots)
        layout.wattTicks = [0, layout.axisMax / 2, layout.axisMax]
        layout.hourTicks = hourTicks(start: start, timeZone: timeZone)
        return layout
    }

    /// Rounds a maximum up to 1, 2, 5 or 10 times a power of ten, so the labels stay round.
    /// Zero or less (and anything that is not a number) gives the default.
    static func niceMax(_ max: Double) -> Double {
        guard max.isFinite, max > 0 else { return defaultAxisMax }
        let magnitude = pow(10, floor(log10(max)))
        let n = max / magnitude
        return step(n) * magnitude
    }

    /// The text of a watt label of the axis: "0 W", "5 W", "0.25 W".
    static func wattLabel(_ watts: Double) -> String {
        String(format: "%g W", watts)
    }

    private static func step(_ n: Double) -> Double {
        if n <= 1 { return 1 }
        if n <= 2 { return 2 }
        return n <= 5 ? 5 : 10
    }

    /// The start of the first minute of the window, in seconds since 1970: the minute of `now` minus 1439 minutes.
    static func windowStart(_ now: Date) -> Double {
        let minute = floor(now.timeIntervalSince1970 / minuteSeconds) * minuteSeconds
        return minute - Double(slotCount - 1) * minuteSeconds
    }

    private static func place(_ row: HistoryRow, in slots: inout [HistoryRow?], start: Double) {
        let index = floor((row.endUTC.timeIntervalSince1970 - start) / minuteSeconds)
        guard index >= 0, index < Double(slotCount) else { return }
        slots[Int(index)] = row
    }

    /// Walks the slots once and lets the four builders take what they need.
    private static func fill(_ layout: inout HistoryChartLayout, from slots: [HistoryRow?]) {
        var line = LineBuilder()
        var dashed = LineBuilder()
        var battery = RunBuilder()
        var states = RunBuilder()
        var highest = 0.0
        for (slot, row) in slots.enumerated() {
            line.feed(slot, row?.deviceW)
            dashed.feed(slot, measuredOnly(row))
            battery.feed(slot, (row?.onBattery ?? false) ? 1 : -1)
            states.feed(slot, row?.state?.rawValue ?? -1)
            highest = max(highest, row?.deviceW ?? measuredOnly(row) ?? 0)
        }
        layout.segments = line.finish()
        layout.measuredSegments = dashed.finish()
        layout.batteryRects = battery.finish()
        layout.stateRects = states.finish()
        layout.axisMax = niceMax(highest)
    }

    /// The measured watts of a row that has no whole-Mac power, else nil.
    private static func measuredOnly(_ row: HistoryRow?) -> Double? {
        row?.deviceW == nil ? row?.measuredW : nil
    }

    /// A label for each full local hour whose number divides by 3.
    private static func hourTicks(start: Double, timeZone: TimeZone) -> [ChartTick] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let startMinute = calendar.component(.minute, from: Date(timeIntervalSince1970: start))
        let toFullHour = (60 - startMinute) % 60
        return (0...24).compactMap { tick(slot: toFullHour + 60 * $0, start: start, calendar: calendar) }
    }

    private static func tick(slot: Int, start: Double, calendar: Calendar) -> ChartTick? {
        guard slot < slotCount else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: start + Double(slot) * minuteSeconds))
        guard let hour = parts.hour, let minute = parts.minute, hour % 3 == 0 else { return nil }
        return ChartTick(x: Double(slot), label: String(format: "%02d:%02d", hour, minute))
    }
}

/// Joins neighbouring slots with the same key (0 or more) into rectangles. Key -1 means none.
private struct RunBuilder {
    private var rects: [ChartRect] = []
    private var key = -1
    private var begin = 0

    /// Takes the key of the next slot. A new key closes the run before it.
    mutating func feed(_ slot: Int, _ slotKey: Int) {
        guard slotKey != key else { return }
        close(at: slot)
        key = slotKey
        begin = slot
    }

    /// Closes the last run at the end of the window.
    mutating func finish() -> [ChartRect] {
        close(at: HistoryChartGeometry.slotCount)
        return rects
    }

    private mutating func close(at end: Int) {
        guard key >= 0 else { return }
        rects.append(ChartRect(x: Double(begin), width: Double(end - begin), state: key))
    }
}

/// Joins neighbouring slots with a value into line pieces drawn through the slot centres.
private struct LineBuilder {
    private var pieces: [[ChartPoint]] = []
    private var points: [ChartPoint] = []

    /// Takes the watts of the next slot. nil ends the current piece.
    mutating func feed(_ slot: Int, _ watts: Double?) {
        guard let watts else {
            close()
            return
        }
        points.append(ChartPoint(x: Double(slot) + 0.5, y: watts))
    }

    /// Ends the last piece at the end of the window.
    mutating func finish() -> [[ChartPoint]] {
        close()
        return pieces
    }

    /// Stores the piece. A lone minute becomes a short flat line across its slot, so it stays visible.
    private mutating func close() {
        defer { points = [] }
        guard let first = points.first else { return }
        guard points.count == 1 else {
            pieces.append(points)
            return
        }
        pieces.append([ChartPoint(x: first.x - 0.5, y: first.y), ChartPoint(x: first.x + 0.5, y: first.y)])
    }
}

/// The room the chart takes: margins, band and legend heights, and the scaling of slots and watts to points.
/// The numbers are those of the Windows HistoryChart.cs.
struct HistoryChartFrame: Equatable {
    static let leftMargin = 46.0
    static let rightMargin = 8.0
    static let topMargin = 8.0
    static let bandHeight = 10.0
    static let hourLabelHeight = 16.0
    static let legendHeight = 18.0
    /// A chart smaller than this is not drawn.
    static let minWidth = 200.0
    static let minHeight = 120.0

    let width: Double
    let height: Double

    init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    var isDrawable: Bool { width >= Self.minWidth && height >= Self.minHeight }
    var plotWidth: Double { width - Self.leftMargin - Self.rightMargin }
    var plotBottom: Double { height - Self.legendHeight - Self.hourLabelHeight - Self.bandHeight - 10 }
    var plotHeight: Double { plotBottom - Self.topMargin }

    /// The X of a slot, in points.
    func x(slot: Double) -> Double {
        Self.leftMargin + slot / Double(HistoryChartGeometry.slotCount) * plotWidth
    }

    /// The Y of a power, in points.
    func y(watts: Double, axisMax: Double) -> Double {
        plotBottom - watts / axisMax * plotHeight
    }
}
