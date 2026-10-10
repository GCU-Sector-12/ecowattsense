import Foundation

/// CPU, GPU, Neural Engine, memory and display engine power from the chip's own
/// energy counters (IOReport). Needs no root itself, but on macOS 27 the counters
/// only move while powermetrics runs (see `PowermetricsPump`). If they do not move,
/// this source ends with `countersNotUpdating`.
///
/// With `pump` it starts a root powermetrics next to it to keep the counters moving.
public struct IOReportPowerSource: PowerSource {
    /// The window of a sample ends when we read it.
    public let arrivalDelay: TimeInterval = 0
    /// How to start a root powermetrics next to it, to keep the counters moving. nil: none.
    public let pump: PumpKind?

    /// How often the counters are read. A sample comes about once per second.
    /// Measured: a reading costs about 5 ms of CPU, so 8 readings per second took 4 to 5% of a core.
    /// Replayed on a real recording, 2 readings per second are as accurate as 8 (1.7 W against
    /// 1.8 W mean error against powermetrics), and 1 per second only a little worse (2.1 W).
    private static let pollInterval: Duration = .milliseconds(500)
    /// The system may delay a wakeup by this much, to run it together with others.
    private static let pollTolerance: Duration = .milliseconds(150)
    /// If the CPU counter does not move for this long, IOReport does not work here.
    private static let frozenAfter: TimeInterval = 5

    public init(pump: PumpKind? = nil) {
        self.pump = pump
    }

    public func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                await poll(into: continuation)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func startPump() async throws -> (any Pump)? {
        guard let pump else { return nil }
        return try await PowermetricsPump.start(pump)
    }

    private func poll(into continuation: AsyncThrowingStream<PowerSample, Error>.Continuation) async {
        let runningPump: (any Pump)?
        do {
            runningPump = try await startPump()
        } catch {
            continuation.finish(throwing: error)
            return
        }
        defer { runningPump?.stop() }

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
            if let error = runningPump?.failure {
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
            try? await Task.sleep(for: Self.pollInterval, tolerance: Self.pollTolerance)
        }
        continuation.finish()
    }
}
