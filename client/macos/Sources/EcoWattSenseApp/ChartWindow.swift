import Foundation

/// The time span the chart shows.
///
/// Without an explicit span the chart fits itself to the oldest and newest point it
/// sees. Those change from one update to the next, and not always forward: whole Mac
/// readings are dated 0.9 s back, chip samples at the middle of their second, so
/// "the point added last" is sometimes older than the one before it. The chart then
/// jumped left and right by about a second, which is about 20 pixels.
///
/// The span ends at the newest time of ANY point. That time never goes back, because
/// points are only added, and old ones leave from the other end.
enum ChartWindow {
    static func span(of points: [PowerPoint], minutes: Int) -> ClosedRange<Date>? {
        guard let end = points.map(\.time).max() else { return nil }
        return end.addingTimeInterval(-Double(minutes) * 60)...end
    }
}
