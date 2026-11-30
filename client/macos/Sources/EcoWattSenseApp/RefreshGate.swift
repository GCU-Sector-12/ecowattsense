import Foundation

/// Decides when the screen should be redrawn.
///
/// The model gets a whole Mac reading and a chip sample every second, and each one used to
/// redraw the whole window (a measured 5% of a core: SwiftUI rebuilt the view tree and the
/// chart six to eight times a second). The gate lets at most one redraw through per
/// `interval`, and the caller does not ask at all while nobody can see the window.
struct RefreshGate {
    let interval: TimeInterval
    private var lastRefresh = Date.distantPast
    private var scheduled = false

    init(interval: TimeInterval) {
        self.interval = interval
    }

    /// How long to wait before redrawing, or nil when a redraw is already on its way.
    /// 0 means: now. `force` skips the wait (the window was just shown).
    mutating func request(at now: Date, force: Bool = false) -> TimeInterval? {
        guard !scheduled else { return nil }
        scheduled = true
        guard !force else { return 0 }
        return max(0, interval - now.timeIntervalSince(lastRefresh))
    }

    mutating func didRefresh(at now: Date) {
        scheduled = false
        lastRefresh = now
    }
}
