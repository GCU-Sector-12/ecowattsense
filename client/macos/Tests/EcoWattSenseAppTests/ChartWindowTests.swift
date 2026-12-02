import Foundation
import Testing
@testable import EcoWattSenseApp

private func point(_ id: Int, _ seconds: Double) -> PowerPoint {
    PowerPoint(id: id, time: Date(timeIntervalSince1970: 1_000_000 + seconds), values: [.wholeMac: 10])
}

/// A minute of points in the order they arrive in the app. Whole Mac readings come about every
/// 1.04 s and are dated 0.9 s back. Chip samples come every second and are dated at the middle
/// of their second. Each one is added when it arrives, so the dates are not in order.
private func arrivals() -> [PowerPoint] {
    var events: [(arrival: Double, date: Double)] = []
    for tick in 0..<58 {
        let arrival = 2.0 + Double(tick) * 1.04
        events.append((arrival, arrival - 0.9))
    }
    for second in 0..<58 {
        let arrival = 2.3 + Double(second)
        events.append((arrival, arrival - 0.5))
    }
    return events.sorted { $0.arrival < $1.arrival }.enumerated().map { point($0.offset, $0.element.date) }
}

@Test func theLastPointAddedIsNotAlwaysTheNewest() {
    // This is why the old window jumped: it ended at the point added last.
    let points = arrivals()
    let lastDates = (1...points.count).map { points[0..<$0].last!.time }
    let goesBack = zip(lastDates, lastDates.dropFirst()).contains { $1 < $0 }
    #expect(goesBack)
}

@Test func theWindowNeverMovesBack() {
    let points = arrivals()
    let ends = (1...points.count).compactMap { ChartWindow.span(of: Array(points[0..<$0]), minutes: 2)?.upperBound }
    for (before, after) in zip(ends, ends.dropFirst()) {
        #expect(after >= before)
    }
}

@Test func theWindowMovesInSmallSteps() {
    let points = arrivals()
    let ends = (1...points.count).compactMap { ChartWindow.span(of: Array(points[0..<$0]), minutes: 2)?.upperBound }
    let biggest = zip(ends, ends.dropFirst()).map { $1.timeIntervalSince($0) }.max() ?? 0
    // One reading moves the end by less than a second and a half. At 900 px for 2 minutes
    // that is under 11 px, and the steps go the same way every time.
    #expect(biggest < 1.5)
}

@Test func theWindowIsAsLongAsTheChosenMinutes() throws {
    let points = arrivals()
    let window = try #require(ChartWindow.span(of: points, minutes: 2))
    #expect(abs(window.upperBound.timeIntervalSince(window.lowerBound) - 120) < 0.001)
}

@Test func noPointsMeansNoWindow() {
    #expect(ChartWindow.span(of: [], minutes: 2) == nil)
}
