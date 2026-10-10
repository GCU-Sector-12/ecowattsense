import Foundation
import IOKit

/// Reads the whole Mac power. Needs no root and no password.
///
/// Two places are read:
/// - the battery controller: charge state, percent, time left, adapter data.
///   It refreshes only once a minute.
/// - the SMC: power of the whole system, adapter input and battery current.
///   These change every second, so they win when they are there. They are put
///   together by `TickAligner`, because the SMC keys are not from the same tick.
public final class SystemPowerReader: @unchecked Sendable {
    private let smc: SMCReader?
    private var aligner = TickAligner()
    private let lock = NSLock()

    public init() {
        smc = try? SMCReader()
    }

    /// How often `poll()` should be called. The SMC has to be watched closely
    /// to see a new tick soon. Without the SMC the stored values change once a minute.
    public var pollInterval: TimeInterval {
        smc == nil ? 1 : 0.125
    }

    /// How long to wait after a new snapshot before looking again. The SMC renews its keys once per
    /// tick, and the shortest tick we measured was 0.90 s (typically 1.04 s), so looking sooner finds
    /// nothing. Then come looks every `pollInterval` until the next tick is seen.
    public var restAfterSnapshot: TimeInterval {
        smc == nil ? 1 : 0.75
    }

    /// One look. Returns a snapshot when there is a new one, else nil.
    public func poll() throws -> SystemPowerSnapshot? {
        guard let smc else {
            return try SystemPowerParser.parse(Self.registryProperties())
        }
        let reading = SMCReading(
            systemWatts: smc.float("PSTR"),
            adapterWatts: smc.float("PDTR"),
            batteryMillivolts: smc.unsigned16("B0AV"),
            batteryMilliamps: smc.signed16("B0AC"),
            date: Date()
        )
        lock.lock()
        let live = aligner.ingest(reading)
        lock.unlock()
        guard let live else { return nil }
        return try SystemPowerParser.parse(Self.registryProperties(), live: live)
    }

    /// Waits for the next snapshot. For tools that need one reading.
    public func readNext(timeout: TimeInterval = 5) throws -> SystemPowerSnapshot {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if let snapshot = try poll() { return snapshot }
            Thread.sleep(forTimeInterval: pollInterval)
        }
        throw SystemPowerError.unreadable
    }

    private static func registryProperties() throws -> [String: Any] {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else { throw SystemPowerError.noBattery }
        defer { IOObjectRelease(service) }

        var properties: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0)
        guard status == KERN_SUCCESS else { throw SystemPowerError.unreadable }
        guard let dictionary = properties?.takeRetainedValue() as? [String: Any] else {
            throw SystemPowerError.unreadable
        }
        return dictionary
    }
}

/// A live stream of whole Mac power readings.
public protocol SystemPowerSource: Sendable {
    func snapshots() -> AsyncThrowingStream<SystemPowerSnapshot, Error>
}

/// Reads the real Mac. A new snapshot comes about once per second.
public struct RegistrySystemPowerSource: SystemPowerSource {
    public init() {}

    public func snapshots() -> AsyncThrowingStream<SystemPowerSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                await poll(into: continuation)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func poll(
        into continuation: AsyncThrowingStream<SystemPowerSnapshot, Error>.Continuation
    ) async {
        let reader = SystemPowerReader()
        while !Task.isCancelled {
            let pause: TimeInterval
            do {
                let snapshot = try reader.poll()
                if let snapshot { continuation.yield(snapshot) }
                pause = snapshot == nil ? reader.pollInterval : reader.restAfterSnapshot
            } catch {
                continuation.finish(throwing: error)
                return
            }
            // A little room lets the system run the wakeup together with other work.
            try? await Task.sleep(for: .seconds(pause), tolerance: .milliseconds(40))
        }
        continuation.finish()
    }
}
