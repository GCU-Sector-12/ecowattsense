import Charts
import SwiftUI

struct ChartCard: View {
    let points: [PowerPoint]
    let minutes: Int
    /// The lines the user ticked in Settings.
    let selected: Set<ChartSeries>

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Power over time, last \(minutes) min")
                content
            }
        }
    }

    /// Ticked lines that have data, in a fixed order.
    private var visible: [ChartSeries] {
        ChartSeries.allCases.filter { series in
            selected.contains(series) && points.contains { $0.values[series] != nil }
        }
    }

    @ViewBuilder private var content: some View {
        if let message = emptyMessage {
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            chart
        }
    }

    /// Why there is no chart, or nil when there is one.
    private var emptyMessage: String? {
        guard !selected.isEmpty else { return "Nothing to show. Tick the lines you want in Settings (the gear)." }
        guard visible.isEmpty else { return nil }
        return "The ticked lines have no data yet. CPU, GPU, Neural Engine and Rest of the Mac need the CPU, GPU and Neural Engine detail."
    }

    // MARK: - Axis range

    private var values: [Double] {
        points.flatMap { point in visible.compactMap { point.values[$0] } }
    }

    /// Room around the data. Never less than 0 to 5 W. Battery can go below 0.
    private var yRange: ClosedRange<Double> {
        let low = min(0, ((values.min() ?? 0) * 1.2).rounded(.down))
        let high = max(5, ((values.max() ?? 0) * 1.2).rounded(.up))
        return low...high
    }

    /// The time span of the chart. It never moves back (see `ChartWindow`).
    private var xRange: ClosedRange<Date> {
        ChartWindow.span(of: points, minutes: minutes) ?? Date()...Date().addingTimeInterval(1)
    }

    private var hasNegative: Bool {
        yRange.lowerBound < 0
    }

    // MARK: - Chart

    private var chart: some View {
        Chart {
            ForEach(visible) { series in
                SeriesMarks(series: series, points: points, withArea: visible.count == 1)
            }
            zeroLine
        }
        .chartForegroundStyleScale(domain: visible.map(\.title), range: visible.map(\.color))
        .chartYScale(domain: yRange)
        .chartXScale(domain: xRange)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(Palette.chartGrid)
                AxisValueLabel {
                    // A fixed width, so the plot does not shift when "5 W" becomes "10 W".
                    Text("\(value.as(Double.self) ?? 0, specifier: "%.0f") W")
                        .frame(width: 42, alignment: .trailing)
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(minHeight: 180)
    }

    /// A line at 0 W, only when the battery goes below it.
    @ChartContentBuilder private var zeroLine: some ChartContent {
        if hasNegative {
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Palette.muted.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }
}

/// One line of the chart. A soft area is added when it is the only line.
private struct SeriesMarks: ChartContent {
    let series: ChartSeries
    let points: [PowerPoint]
    let withArea: Bool

    private var own: [(point: PowerPoint, watts: Double)] {
        points.compactMap { point in point.values[series].map { (point, $0) } }
    }

    var body: some ChartContent {
        ForEach(own, id: \.point.id) { item in
            LineMark(
                x: .value("Time", item.point.time),
                y: .value("Watts", item.watts),
                series: .value("Line", series.title)
            )
            .foregroundStyle(by: .value("Line", series.title))
            .lineStyle(StrokeStyle(lineWidth: 2, dash: series.isDerived ? [6, 4] : []))
        }
        if withArea {
            ForEach(own, id: \.point.id) { item in
                AreaMark(
                    x: .value("Time", item.point.time),
                    y: .value("Watts", item.watts),
                    series: .value("Area", series.title)
                )
                .foregroundStyle(series.color.opacity(0.12))
            }
        }
    }
}
