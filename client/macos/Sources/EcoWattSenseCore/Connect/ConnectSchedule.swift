// When the client asks the server again while it waits for the admin. Pure, so tests need no time.
import Foundation

/// 2 seconds apart in the first 30 seconds, then 5 seconds apart, until the lifetime is over.
struct ConnectSchedule {
    let lifetime: TimeInterval
    private(set) var elapsed: TimeInterval = 0

    init(lifetime: TimeInterval) {
        self.lifetime = lifetime
    }

    /// The next pause before asking, or nil when the lifetime is over.
    mutating func next() -> TimeInterval? {
        nil
    }
}
