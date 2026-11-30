// DonutGeometry.swift: the numbers behind the donut "Energy by state (24 h)": arcs in degrees and the
// texts of the centre and of the legend. The energy per state comes from HistorySummary in Core
// (same rules as the Windows DonutGeometry.cs); this file only adds the angles. Pure, so a test can check it.
// Used by HistoryViewModel (builds the layout) and DonutView (draws it).
import EcoWattSenseCore
import Foundation

/// One state of the donut. Angles are degrees clockwise from the top.
struct DonutSlice: Equatable {
    let state: ActivityState
    let kwh: Double
    /// 0 to 100.
    let percent: Double
    let startAngle: Double
    /// 0 when the state has no energy.
    let sweepAngle: Double
}

/// Three slices in the order Active, Idle, Unused, and the total.
struct DonutLayout: Equatable {
    /// False when no row counted or the total energy is zero.
    let hasData: Bool
    let totalKwh: Double
    /// Always three. When `hasData` the sweep angles add up to exactly 360.
    let slices: [DonutSlice]
}

enum DonutGeometry {
    /// Builds the layout of the rows that ended in the last 24 hours before `now`.
    static func build(rows: [HistoryRow], now: Date) -> DonutLayout {
        let breakdown = HistorySummary.energyByState(rows: rows, now: now)
        guard breakdown.hasData, breakdown.totalKwh > 0 else { return empty(breakdown) }
        return layout(of: breakdown)
    }

    /// A point on a circle. 0 degrees is the top, 90 the right. Y grows downwards, as in the views.
    static func pointOnCircle(centreX: Double, centreY: Double, radius: Double, degrees: Double) -> (x: Double, y: Double) {
        let radians = degrees * Double.pi / 180
        return (centreX + radius * sin(radians), centreY - radius * cos(radians))
    }

    private static func empty(_ breakdown: StateEnergyBreakdown) -> DonutLayout {
        let slices = breakdown.slices.map {
            DonutSlice(state: $0.state, kwh: 0, percent: 0, startAngle: 0, sweepAngle: 0)
        }
        return DonutLayout(hasData: false, totalKwh: 0, slices: slices)
    }

    /// The last slice with energy ends at exactly 360 degrees, so rounding never leaves a gap.
    private static func layout(of breakdown: StateEnergyBreakdown) -> DonutLayout {
        let energies = breakdown.slices.map(\.kwh)
        let last = energies.lastIndex { $0 > 0 } ?? 0
        var before = 0.0
        var slices: [DonutSlice] = []
        for (index, slice) in breakdown.slices.enumerated() {
            let start = index > last ? 360 : before / breakdown.totalKwh * 360
            let end = index >= last ? 360 : (before + slice.kwh) / breakdown.totalKwh * 360
            slices.append(DonutSlice(state: slice.state, kwh: slice.kwh, percent: slice.kwh / breakdown.totalKwh * 100, startAngle: start, sweepAngle: end - start))
            before += slice.kwh
        }
        return DonutLayout(hasData: true, totalKwh: breakdown.totalKwh, slices: slices)
    }
}

/// One line of the legend: the state, its word and its percent ("-" without data).
struct DonutLegendRow: Equatable {
    let state: ActivityState
    let word: String
    let percent: String
}

/// The texts of the donut: the total in the centre with its caption, and the legend.
struct DonutText: Equatable {
    let total: String
    let caption: String
    let legend: [DonutLegendRow]

    static func make(_ layout: DonutLayout) -> DonutText {
        DonutText(
            total: layout.hasData ? String(format: "%.2f", layout.totalKwh) : "No data",
            caption: layout.hasData ? "kWh in 24 h" : "",
            legend: layout.slices.map { row(for: $0, hasData: layout.hasData) })
    }

    private static func row(for slice: DonutSlice, hasData: Bool) -> DonutLegendRow {
        DonutLegendRow(state: slice.state, word: word(of: slice.state), percent: hasData ? String(format: "%.1f %%", slice.percent) : "-")
    }

    /// The word of a state. A state is always shown with its word.
    static func word(of state: ActivityState) -> String {
        switch state {
        case .active: "Active"
        case .idle: "Idle"
        case .unused: "Unused"
        }
    }
}
