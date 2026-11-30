import Foundation

/// The text of the menu bar item: the average power of the last few seconds.
///
/// Each time the title changes, the menu bar redraws the item for itself and for the copies it keeps
/// (measured: this was the only work left on the main thread while the window was hidden). A title
/// that jumps by a tenth of a watt every second is also tiring to read. So the title is the
/// average of the readings since the last change, and it changes at most every few seconds.
struct MenuBarTitle {
    /// The least time between two changes of the title.
    static let interval: TimeInterval = 3

    private var sum = 0.0
    private var count = 0
    private var lastChange = Date.distantPast

    /// Adds a reading in watts. Returns the new title when it is time to change it, else nil.
    mutating func add(watts: Double, at now: Date) -> String? {
        sum += watts
        count += 1
        guard now.timeIntervalSince(lastChange) >= Self.interval else { return nil }

        let average = sum / Double(count)
        sum = 0
        count = 0
        lastChange = now
        return String(format: "%.1f W", average)
    }
}
