// DonutView.swift: the ring "Energy by state (24 h)" with the total in its centre, and the legend.
// Drawn once per data change with shapes (Circle with trim), not frame by frame, so the GPU does the work.
// The numbers come from DonutGeometry (angles) and DonutText (words). Used by the Monitoring card.
import EcoWattSenseCore
import SwiftUI

/// The color of a state. Green, amber and grey are only for the three states.
enum StateColor {
    static func color(for state: ActivityState) -> Color {
        switch state {
        case .active: Palette.stateActive
        case .idle: Palette.stateIdle
        case .unused: Palette.stateUnused
        }
    }
}

/// The ring and its centre text: about 110 points, thickness 14. Without data an empty ring and "No data".
struct DonutView: View {
    static let size: CGFloat = 110
    static let thickness: CGFloat = 14
    /// A slice this long or longer is drawn as a full ring, because an arc of 360 degrees has no visible ends.
    static let fullCircleDegrees = 359.99

    let layout: DonutLayout
    let text: DonutText

    var body: some View {
        ZStack {
            ring
            centre
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityElement(children: .combine)
    }

    private var ring: some View {
        ZStack {
            Circle().inset(by: Self.thickness / 2).stroke(Palette.emptyRing, lineWidth: Self.thickness).opacity(layout.hasData ? 0 : 1)
            ForEach(layout.slices, id: \.state) { DonutArc(slice: $0) }
        }
    }

    private var centre: some View {
        VStack(spacing: 0) {
            Text(text.total)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
            Text(text.caption)
                .font(.system(size: 10))
                .foregroundStyle(Palette.muted)
        }
        .foregroundStyle(Palette.text)
    }
}

/// The arc of one state. Nothing for a state without energy.
private struct DonutArc: View {
    let slice: DonutSlice

    var body: some View {
        Circle()
            .inset(by: DonutView.thickness / 2)
            .trim(from: slice.startAngle / 360, to: min(slice.startAngle + slice.sweepAngle, 360) / 360)
            .stroke(StateColor.color(for: slice.state), style: StrokeStyle(lineWidth: DonutView.thickness))
            .rotationEffect(.degrees(-90))
            .opacity(slice.sweepAngle > 0 ? 1 : 0)
    }
}

/// The legend: a square, the state word and its percent, one line for each state.
struct DonutLegend: View {
    let rows: [DonutLegendRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.state) { LegendLine(row: $0) }
        }
    }
}

private struct LegendLine: View {
    let row: DonutLegendRow

    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(StateColor.color(for: row.state)).frame(width: 10, height: 10)
            Text(row.word).frame(width: 56, alignment: .leading)
            Text(row.percent).monospacedDigit().frame(width: 56, alignment: .leading)
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.muted)
    }
}
