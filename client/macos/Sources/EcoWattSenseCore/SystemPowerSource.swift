import Foundation
import IOKit

/// Reads the whole Mac power once. Needs no root and no password.
///
/// Two places are read:
/// - the battery controller: charge state, percent, time left, adapter data.
///   It refreshes only once a minute.
/// - the SMC: power of the whole system, adapter input and battery current.
///   These change every second, so they win when they are there.
public final class SystemPowerReader: @unchecked Sendable {
    private let smc: SMCReader?

    public init() {
        smc = try? SMCReader()
    }

    public func read() throws -> SystemPowerSnapshot {
        try SystemPowerParser.parse(Self.registryProperties(), live: liveReadings())
    }

    private func liveReadings() -> LiveReadings? {
        guard let smc else { return nil }
        return LiveReadings(
            systemWatts: smc.float("PSTR"),
            adapterWatts: smc.float("PDTR"),
            batteryMillivolts: smc.unsigned16("B0AV"),
            batteryMilliamps: smc.signed16("B0AC")
        )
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

/// Reads the real Mac once per second.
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
            do {
                continuation.yield(try reader.read())
            } catch {
                continuation.finish(throwing: error)
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        continuation.finish()
    }
}
