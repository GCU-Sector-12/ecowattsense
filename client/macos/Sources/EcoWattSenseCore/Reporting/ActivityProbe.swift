import CoreGraphics
import Foundation
import IOKit

/// What the client asks the Mac about its user and its load. Tests use a fake one.
public protocol ActivityProbe: Sendable {
    /// Seconds since the last key, mouse or trackpad event.
    func idleSeconds() -> Int
    func screenLocked() -> Bool
    /// Average CPU load since the last call, 0 to 100. nil on the first call, which only sets the start.
    func cpuPercentSinceLastCall() -> Double?
}

/// The real Mac. None of this needs a password or a permission, and it reads no content:
/// only how long ago the last input was, not what was typed.
public final class MacActivityProbe: ActivityProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var previousTicks: [UInt32]?

    public init() {}

    public func idleSeconds() -> Int {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }
        let property = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)
        guard let nanoseconds = property?.takeRetainedValue() as? UInt64 else { return 0 }
        return Int(nanoseconds / 1_000_000_000)
    }

    /// The key is only there while the screen is locked.
    public func screenLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (session?["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    public func cpuPercentSinceLastCall() -> Double? {
        guard let ticks = Self.cpuTicks() else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let before = previousTicks
        previousTicks = ticks
        guard let before else { return nil }
        return Self.percent(from: before, to: ticks)
    }

    /// Ticks of user, system, idle and nice time, summed over all cores.
    static func cpuTicks() -> [UInt32]? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, reboundPointer, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
    }

    /// Busy share of the ticks between two looks. Order: user, system, idle, nice.
    static func percent(from before: [UInt32], to after: [UInt32]) -> Double? {
        let change = zip(after, before).map { Double($0 &- $1) }
        let total = change.reduce(0, +)
        guard total > 0 else { return nil }
        let idle = change[2]
        return min(100, max(0, (total - idle) / total * 100))
    }
}
