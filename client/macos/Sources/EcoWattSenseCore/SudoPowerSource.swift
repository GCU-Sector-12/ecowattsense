import Foundation

/// powermetrics through `sudo -n`, without a password.
///
/// It works after Scripts/install-passwordless-powermetrics.sh was run once. That
/// script adds a sudoers rule for exactly this command, so the arguments here
/// must not change. Without the rule `sudo -n` fails at once and we say so.
///
/// The app owns the process and reads its output through a pipe. When the app
/// quits or stops reading, powermetrics gets SIGPIPE on its next write and ends.
public struct SudoPowerSource: PowerSource {
    public let arrivalDelay: TimeInterval = ChipMatcher.powermetricsDelay

    public static let sudo = URL(fileURLWithPath: "/usr/bin/sudo")

    /// Exactly what the sudoers rule allows.
    public static var arguments: [String] {
        ["-n", PowerMetricsRunner.executable.path]
            + PowerMetricsRunner.arguments(sampleCount: nil, intervalMilliseconds: 1000)
    }

    public init() {}

    public func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    try SudoPowerSource.run(into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// What went wrong, from what sudo said and its exit status. nil when all is well.
    static func failure(status: Int32, message: String) -> PowerMetricsError? {
        guard status != 0 else { return nil }
        let needsPassword = message.contains("a password is required")
            || message.contains("a terminal is required")
            || message.contains("not allowed to run")
        guard !needsPassword else { return .passwordlessNotSet }
        return .powermetricsFailed(status: status, message: message)
    }

    private static func run(
        into continuation: AsyncThrowingStream<PowerSample, Error>.Continuation
    ) throws {
        let process = Process()
        process.executableURL = sudo
        process.arguments = arguments
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        try process.run()

        var decoder = PowerStreamDecoder()
        let reader = output.fileHandleForReading
        while !Task.isCancelled {
            let data = reader.availableData
            guard !data.isEmpty else { break }
            try decoder.feed(data).forEach { continuation.yield($0) }
        }
        try? reader.close()
        guard !Task.isCancelled else { return }

        process.waitUntilExit()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if let error = failure(status: process.terminationStatus, message: message) { throw error }
        throw PowerMetricsError.streamEnded
    }
}
