// HistoryChartView.swift: draws the 24 hour chart from a HistoryChartLayout: the battery band behind, a grid with
// watt labels, the line of the whole Mac power (dashed where only the measured part is known), the band of the state
// of each minute, hour labels and a legend. A gap in the data stays a gap.
// Drawn with SwiftUI shapes, once per data change or size change (the view is Equatable and the parent uses
// `.equatable()`), never frame by frame, so the GPU renders it. Geometry: HistoryChartGeometry.swift.
import EcoWattSenseCore
import SwiftUI

/// The chart. The card around it is made by the caller.
struct HistoryChartView: View, Equatable {
    let layout: HistoryChartLayout

    var body: some View {
        GeometryReader { proxy in
            ChartPlot(layout: layout, frame: HistoryChartFrame(width: proxy.size.width, height: proxy.size.height))
        }
    }
}

/// The picture inside a known size. A chart too small to read is left empty.
private struct ChartPlot: View {
    let layout: HistoryChartLayout
    let frame: HistoryChartFrame

    var body: some View {
        if frame.isDrawable {
            drawing
        } else {
            Color.clear
        }
    }

    private var drawing: some View {
        ZStack(alignment: .topLeading) {
            RunShape(rects: layout.batteryRects, frame: frame, top: HistoryChartFrame.topMargin, height: frame.plotHeight)
                .fill(Palette.batteryBand)
            gridLines
            linePieces
            stateBand
            hourLabels
            ChartLegend(showsDashed: !layout.measuredSegments.isEmpty)
                .padding(.leading, HistoryChartFrame.leftMargin)
                .padding(.bottom, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(width: frame.width, height: frame.height)
    }

    private var gridLines: some View {
        ForEach(layout.wattTicks, id: \.self) { WattTick(watts: $0, axisMax: layout.axisMax, frame: frame) }
    }

    private var linePieces: some View {
        ZStack {
            LineShape(pieces: layout.segments, axisMax: layout.axisMax, frame: frame)
                .stroke(Palette.historyLine, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            LineShape(pieces: layout.measuredSegments, axisMax: layout.axisMax, frame: frame)
                .stroke(Palette.historyLine, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: [4.5, 3]))
        }
    }

    private var stateBand: some View {
        ZStack {
            stateRuns(.active)
            stateRuns(.idle)
            stateRuns(.unused)
        }
    }

    private func stateRuns(_ state: ActivityState) -> some View {
        RunShape(
            rects: layout.stateRects.filter { $0.state == state.rawValue }, frame: frame,
            top: frame.plotBottom + 4, height: HistoryChartFrame.bandHeight
        )
        .fill(StateColor.color(for: state))
    }

    private var hourLabels: some View {
        ForEach(layout.hourTicks, id: \.x) { HourLabel(tick: $0, frame: frame) }
    }
}

/// Rectangles of runs of slots: the battery band and the state band.
private struct RunShape: Shape {
    let rects: [ChartRect]
    let frame: HistoryChartFrame
    let top: Double
    let height: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        rects.forEach { path.addRect(box(of: $0)) }
        return path
    }

    private func box(of run: ChartRect) -> CGRect {
        let width = run.width / Double(HistoryChartGeometry.slotCount) * frame.plotWidth
        return CGRect(x: frame.x(slot: run.x), y: top, width: max(width, 0), height: height)
    }
}

/// The line pieces of the chart. Each piece is a polyline through its points.
private struct LineShape: Shape {
    let pieces: [[ChartPoint]]
    let axisMax: Double
    let frame: HistoryChartFrame

    func path(in rect: CGRect) -> Path {
        var path = Path()
        pieces.forEach { add($0, to: &path) }
        return path
    }

    private func add(_ piece: [ChartPoint], to path: inout Path) {
        guard let first = piece.first else { return }
        path.move(to: point(first))
        piece.dropFirst().forEach { path.addLine(to: point($0)) }
    }

    private func point(_ p: ChartPoint) -> CGPoint {
        CGPoint(x: frame.x(slot: p.x), y: frame.y(watts: p.y, axisMax: axisMax))
    }
}

/// One horizontal grid line with its watt label on the left.
private struct WattTick: View {
    let watts: Double
    let axisMax: Double
    let frame: HistoryChartFrame

    var body: some View {
        let y = frame.y(watts: watts, axisMax: axisMax)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Palette.historyGrid)
                .frame(width: frame.plotWidth, height: 1)
                .position(x: HistoryChartFrame.leftMargin + frame.plotWidth / 2, y: y)
            Text(HistoryChartGeometry.wattLabel(watts))
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .frame(width: HistoryChartFrame.leftMargin - 6, alignment: .trailing)
                .position(x: (HistoryChartFrame.leftMargin - 6) / 2, y: y)
        }
    }
}

/// One hour label under the state band.
private struct HourLabel: View {
    let tick: ChartTick
    let frame: HistoryChartFrame

    var body: some View {
        Text(tick.label)
            .font(.system(size: 11))
            .foregroundStyle(Palette.muted)
            .frame(width: 44)
            .position(x: frame.x(slot: tick.x), y: frame.plotBottom + 4 + HistoryChartFrame.bandHeight + 1 + 8)
    }
}

/// The legend: the line, the battery band, the three states with their words, and the dashed part when it is drawn.
private struct ChartLegend: View {
    let showsDashed: Bool

    var body: some View {
        HStack(spacing: 16) {
            LegendItem(color: Palette.historyLine, word: "Power", isLine: true)
            LegendItem(color: Palette.batteryBand, word: "Battery")
            LegendItem(color: Palette.stateActive, word: "Active")
            LegendItem(color: Palette.stateIdle, word: "Idle")
            LegendItem(color: Palette.stateUnused, word: "Unused")
            dashedItem
        }
    }

    @ViewBuilder private var dashedItem: some View {
        if showsDashed {
            LegendItem(color: Palette.historyLine, word: "Measured part only (dashed)", isLine: true)
        }
    }
}

private struct LegendItem: View {
    let color: Color
    let word: String
    var isLine = false

    var body: some View {
        HStack(spacing: 4) {
            swatch
            Text(word).font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
    }

    private var swatch: some View {
        RoundedRectangle(cornerRadius: isLine ? 1 : 0)
            .fill(color)
            .frame(width: 10, height: isLine ? 2 : 10)
    }
}
