import Foundation

/// Anything that can deliver a live stream of hardware power samples.
/// The app only knows this protocol, so the way we get root can change later.
public protocol PowerSource: Sendable {
    func samples() -> AsyncThrowingStream<PowerSample, Error>

    /// How long after the end of its interval a sample arrives. Used to put the
    /// sample at the right moment (see `ChipMatcher`). 0 when we read the counters ourselves.
    var arrivalDelay: TimeInterval { get }
}

/// Reads samples from a named pipe (FIFO) that another process writes to.
/// The pipe means nothing is stored on disk. When we stop reading, the writer
/// gets SIGPIPE on its next write and ends.
public struct FifoPowerSource: PowerSource {
    let startWriter: @Sendable (URL) throws -> Void

    /// `startWriter` starts a background process that writes into the given pipe.
    /// It must return once that process runs.
    init(startWriter: @escaping @Sendable (URL) throws -> Void) {
        self.startWriter = startWriter
    }

    /// TEMPORARY source for the first live window.
    ///
    /// macOS shows its own administrator password dialog (through `osascript`).
    /// A root `powermetrics` then writes into the pipe, which only this user can reach.
    ///
    /// Known weakness: root opens a path inside a user owned folder. A process
    /// of the same user could swap the pipe for a symlink. The final design
    /// (launch daemon or sudoers rule) replaces this source.
    public static let administratorPrompt = FifoPowerSource { fifo in
        let arguments = PowerMetricsRunner.arguments(sampleCount: nil, intervalMilliseconds: 1000)
        let command = ([PowerMetricsRunner.executable.path] + arguments).joined(separator: " ")
        let shell = "\(command) > '\(fifo.path)' 2>/dev/null < /dev/null &"
        try AppleScriptShell.run(shell, asAdministrator: true)
    }

    /// A powermetrics sample, placed in the time frame of the IOReport readings.
    public var arrivalDelay: TimeInterval { ChipMatcher.powermetricsDelay }

    public func samples() -> AsyncThrowingStream<PowerSample, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    try read(into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func read(
        into continuation: AsyncThrowingStream<PowerSample, Error>.Continuation
    ) throws {
        let fifo = try Self.makeFifo()
        defer { try? FileManager.default.removeItem(at: fifo.deletingLastPathComponent()) }

        // The reading end must be open BEFORE the writer starts. The writer's
        // shell blocks on opening the pipe until a reader exists, and osascript
        // waits for that shell. Opening the reader later is a deadlock.
        let reader = try Self.openReader(fifo)
        defer { try? reader.close() }

        try startWriter(fifo)
        try Self.makeBlocking(reader)

        var decoder = PowerStreamDecoder()
        while !Task.isCancelled {
            let data = reader.availableData
            guard !data.isEmpty else { throw PowerMetricsError.streamEnded }
            try decoder.feed(data).forEach { continuation.yield($0) }
        }
    }

    /// Opens the pipe for reading without waiting for a writer.
    private static func openReader(_ fifo: URL) throws -> FileHandle {
        let descriptor = open(fifo.path, O_RDONLY | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw PowerMetricsError.powermetricsFailed(status: errno, message: "cannot open pipe")
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    /// From now on a read waits for data instead of returning at once.
    private static func makeBlocking(_ reader: FileHandle) throws {
        let descriptor = reader.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags & ~O_NONBLOCK) >= 0 else {
            throw PowerMetricsError.powermetricsFailed(status: errno, message: "cannot set pipe mode")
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
}

/// Runs a shell command through `osascript`, optionally with the macOS
/// administrator password dialog.
enum AppleScriptShell {
    /// Returns when osascript returns. Put `&` at the end of `shell` to keep
    /// a process running in the background.
    static func run(_ shell: String, asAdministrator: Bool) throws {
        let suffix = asAdministrator ? " with administrator privileges" : ""
        let script = "do shell script \"\(shell)\"\(suffix)"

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
