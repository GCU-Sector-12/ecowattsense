import Foundation

/// How a root powermetrics is started next to the app.
public enum PumpKind: Sendable {
    /// Through the passwordless sudo rule (Scripts/install-passwordless-powermetrics.sh).
    case sudo
    /// Through the macOS administrator password dialog. For this session only.
    case passwordDialog
}

/// A root powermetrics that runs next to the app, only to keep the chip energy
/// counters moving. On macOS 27 the IOReport counters of CPU, memory and the
/// display engine move only while a process with Apple's entitlement (powermetrics)
/// is running. Measured: they moved for the 3 seconds powermetrics ran and stood
/// still before and after.
///
/// The app reads the output and throws it away. That ties the life of the process
/// to the app: when the app ends, the pipe closes and powermetrics gets SIGPIPE on
/// its next write.
protocol Pump: AnyObject, Sendable {
    /// Why the pump is not running any more, or nil while it runs.
    var failure: Error? { get }
    func stop()
}

enum PowermetricsPump {
    /// Starts the pump and returns when powermetrics runs. Throws when it cannot start:
    /// `passwordlessNotSet` without the sudoers rule, `adminCancelled` when the user
    /// pressed Cancel in the dialog.
    static func start(_ kind: PumpKind) async throws -> any Pump {
        switch kind {
        case .sudo: return try SudoPump()
        case .passwordDialog: return try await DialogPump.started()
        }
    }
}

/// powermetrics through `sudo -n`. Fails within a few milliseconds without the rule.
final class SudoPump: Pump, @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let errors = Pipe()

    init() throws {
        process.executableURL = SudoPowerSource.sudo
        process.arguments = SudoPowerSource.arguments
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        try process.run()

        let reader = output.fileHandleForReading
        DispatchQueue.global(qos: .utility).async {
            while !reader.availableData.isEmpty {}
        }

        Thread.sleep(forTimeInterval: 0.3)
        if let error = failure { throw error }
    }

    var failure: Error? {
        guard !process.isRunning else { return nil }
        let message = String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self)
        return SudoPowerSource.failure(status: process.terminationStatus, message: message)
            ?? PowerMetricsError.streamEnded
    }

    func stop() {
        try? output.fileHandleForReading.close()
        // sudo may refuse a signal from us. The closed pipe ends powermetrics anyway.
        if process.isRunning { process.terminate() }
    }

    deinit {
        stop()
    }
}

/// powermetrics through the macOS password dialog. It reuses the pipe of `FifoPowerSource`
/// and throws the samples away. Ready when the first sample arrived.
final class DialogPump: Pump, @unchecked Sendable {
    private let lock = NSLock()
    private var ended: Error?
    private var task: Task<Void, Never>?

    static func started() async throws -> DialogPump {
        let pump = DialogPump()
        let (ready, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let stream = FifoPowerSource.administratorPrompt.samples()
        pump.task = Task { await pump.drain(stream, ready: signal) }
        for await _ in ready { break }
        if let error = pump.failure { throw error }
        return pump
    }

    var failure: Error? {
        lock.lock()
        defer { lock.unlock() }
        return ended
    }

    func stop() {
        task?.cancel()
    }

    private func drain(
        _ stream: AsyncThrowingStream<PowerSample, Error>,
        ready: AsyncStream<Void>.Continuation
    ) async {
        do {
            for try await _ in stream { ready.yield() }
            record(PowerMetricsError.streamEnded)
        } catch {
            record(error)
        }
        ready.finish()
    }

    private func record(_ error: Error) {
        lock.lock()
        ended = error
        lock.unlock()
    }

    deinit {
        stop()
    }
}
