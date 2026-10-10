import Foundation

/// Anything that can deliver a live stream of hardware power samples.
/// The app only knows this protocol, so the way we get root can change later.
public protocol PowerSource: Sendable {
    func samples() -> AsyncThrowingStream<PowerSample, Error>
}

/// TEMPORARY source for the first live window.
///
/// macOS shows its own administrator password dialog (through `osascript`).
/// A root `powermetrics` then writes into a named pipe (FIFO) that only this
/// user can reach. The pipe means nothing is stored on disk, and when the app
/// quits, `powermetrics` gets SIGPIPE on its next write and stops.
///
/// Known weakness: root opens a path inside a user owned folder. A process
/// of the same user could swap the pipe for a symlink. The final design
/// (launch daemon or sudoers rule) replaces this source.
public struct AdminPromptPowerSource: PowerSource {
    public init() {}

    public func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    try AdminPromptPowerSource.read(into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func read(
        into continuation: AsyncThrowingStream<PowerSample, Error>.Continuation
    ) throws {
        let fifo = try makeFifo()
        defer { try? FileManager.default.removeItem(at: fifo.deletingLastPathComponent()) }

        try startPowermetrics(writingTo: fifo)

        // Blocks until powermetrics opens the other end of the pipe.
        let reader = try FileHandle(forReadingFrom: fifo)
        defer { try? reader.close() }

        var decoder = PowerStreamDecoder()
        while !Task.isCancelled {
            let data = reader.availableData
            guard !data.isEmpty else { throw PowerMetricsError.streamEnded }
            try decoder.feed(data).forEach { continuation.yield($0) }
        }
    }

    private static func makeFifo() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("ecowattsense-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        let fifo = directory.appendingPathComponent("power.fifo")
        guard mkfifo(fifo.path, 0o600) == 0 else {
            throw PowerMetricsError.powermetricsFailed(status: errno, message: "mkfifo failed")
        }
        return fifo
    }

    /// Returns when the password was accepted and powermetrics runs in the background.
    private static func startPowermetrics(writingTo fifo: URL) throws {
        let arguments = PowerMetricsRunner.arguments(sampleCount: nil, intervalMilliseconds: 1000)
        let command = ([PowerMetricsRunner.executable.path] + arguments).joined(separator: " ")
        let shell = "\(command) > '\(fifo.path)' 2>/dev/null < /dev/null &"
        let script = "do shell script \"\(shell)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice

        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return }

        let message = String(
            decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self
        )
        // AppleScript error -128 means the user pressed Cancel.
        guard !message.contains("-128") else { throw PowerMetricsError.adminCancelled }
        throw PowerMetricsError.powermetricsFailed(
            status: process.terminationStatus, message: message
        )
    }
}
