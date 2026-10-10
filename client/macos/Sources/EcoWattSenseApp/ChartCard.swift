import Charts
import SwiftUI

struct ChartCard: View {
    let points: [PowerPoint]
    let maxWatts: Double

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Total power, last 2 minutes")
                chart
            }
        }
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
            }
        }
        .frame(minHeight: 160)
    }
}
