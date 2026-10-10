import Foundation

/// CPU, GPU, Neural Engine, memory and display engine power from the chip's own
/// energy counters (IOReport). Needs no root itself, but on macOS 27 the counters
/// only move while powermetrics runs (see `PowermetricsPump`). If they do not move,
/// this source ends with `countersNotUpdating`.
///
/// With `withPump` it starts a powermetrics through the passwordless sudo rule to
/// keep the counters moving.
public struct IOReportPowerSource: PowerSource {
    /// The window of a sample ends when we read it.
    public let arrivalDelay: TimeInterval = 0
    /// Run powermetrics next to it, to keep the counters moving.
    public let withPump: Bool

    /// How often the counters are read. A sample comes about once per second.
    private static let pollInterval: UInt64 = 125_000_000
    /// If the CPU counter does not move for this long, IOReport does not work here.
    private static let frozenAfter: TimeInterval = 5

    public init(withPump: Bool = false) {
        self.withPump = withPump
    }

    public func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                await poll(into: continuation)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func poll(into continuation: AsyncThrowingStream<PowerSample, Error>.Continuation) async {
        let pump: PowermetricsPump?
        do {
            pump = withPump ? try PowermetricsPump() : nil
        } catch {
            continuation.finish(throwing: error)
            return
        }
        defer { pump?.stop() }

        let reader: IOReportReader
        do {
            reader = try IOReportReader()
        } catch {
            continuation.finish(throwing: error)
            return
        }

        var sampler = EnergySampler()
        var lastCPU: Double?
        var lastMove = Date()
        while !Task.isCancelled {
            let now = Date()
            if let error = pump?.failure {
                continuation.finish(throwing: error)
                return
            }
            guard let counters = reader.read() else {
                continuation.finish(throwing: IOReportError.noEnergyChannels)
                return
            }
            if counters.cpu != lastCPU { lastMove = now }
            lastCPU = counters.cpu
            guard now.timeIntervalSince(lastMove) < Self.frozenAfter else {
                continuation.finish(throwing: IOReportError.countersNotUpdating)
                return
            }
            if let sample = sampler.ingest(counters, at: now) { continuation.yield(sample) }
            try? await Task.sleep(nanoseconds: Self.pollInterval)
        }
        continuation.finish()
    }
}
