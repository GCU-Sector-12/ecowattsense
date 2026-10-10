import Charts
import SwiftUI

struct ChartCard: View {
    let points: [PowerPoint]
    let minutes: Int
    let title: String

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "\(title), last \(minutes) min")
                chart
            }
        }
    }

    /// Room above the highest point, and never less than 5 W.
    private var maxWatts: Double {
        let peak = points.map(\.totalWatts).max() ?? 0
        return max(5, (peak * 1.2).rounded(.up))
    }

    private var chart: some View {
        Chart(points) { point in
            AreaMark(
                x: .value("Time", point.time),
                y: .value("Watts", point.totalWatts)
            )
            .foregroundStyle(Palette.chartFill)
            LineMark(
                x: .value("Time", point.time),
                y: .value("Watts", point.totalWatts)
            )
            .foregroundStyle(Palette.chartLine)
            .lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartYScale(domain: 0...maxWatts)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(Palette.chartGrid)
                AxisValueLabel("\(value.as(Double.self) ?? 0, specifier: "%.0f") W")
                    .foregroundStyle(Palette.muted)
            }
        }
        .frame(minHeight: 160)
    }
}
