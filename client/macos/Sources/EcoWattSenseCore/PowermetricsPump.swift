import Foundation

/// A root powermetrics that runs next to the app, only to keep the chip energy
/// counters moving. On macOS 27 the IOReport counters of CPU, memory and the
/// display engine move only while a process with Apple's entitlement (powermetrics)
/// is running. Measured: they moved for the 3 seconds powermetrics ran and stood
/// still before and after.
///
/// It needs the sudoers rule from Scripts/install-passwordless-powermetrics.sh.
/// The app reads the output and throws it away. That ties the life of the
/// process to the app: when the app ends, the pipe closes and powermetrics gets
/// SIGPIPE on its next write.
final class PowermetricsPump: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let errors = Pipe()

    /// Starts the pump. Throws `passwordlessNotSet` at once when the rule is missing.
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

        // `sudo -n` without the rule fails within a few milliseconds.
        Thread.sleep(forTimeInterval: 0.3)
        if let error = failure { throw error }
    }

    /// Why the pump is not running, or nil while it runs.
    var failure: PowerMetricsError? {
        guard !process.isRunning else { return nil }
        let message = String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self)
        return SudoPowerSource.failure(status: process.terminationStatus, message: message)
            ?? .streamEnded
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
