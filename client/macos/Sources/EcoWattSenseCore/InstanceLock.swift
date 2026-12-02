import Foundation

/// One running copy of the app for each folder of files.
///
/// The lock is held as long as the process lives. The system gives it back by itself when the process
/// ends, also when it crashes or is killed, so there is never an old lock to clean up. (A check of the
/// list of running programs would not do: two copies started at the same moment could both pass it.)
public final class InstanceLock: @unchecked Sendable {
    public enum Claim {
        case acquired(InstanceLock)
        /// Another copy holds the lock.
        case alreadyRunning
        /// The lock file cannot be made (a read-only disk, for example). The app then runs anyway:
        /// not starting at all would be worse than a second copy.
        case unavailable
    }

    private let descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit {
        close(descriptor)  // closing the file also gives the lock back
    }

    public static func claim(at file: URL) -> Claim {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // O_CLOEXEC is needed: a child process (powermetrics) must not inherit the file. The lock would
        // stay as long as the child lives, even after this app has quit.
        let descriptor = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return .unavailable }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(descriptor)
            return busy ? .alreadyRunning : .unavailable
        }
        writeProcessID(to: descriptor)
        return .acquired(InstanceLock(descriptor: descriptor))
    }

    /// Only for a person who looks into the file: which process holds the lock.
    private static func writeProcessID(to descriptor: Int32) {
        ftruncate(descriptor, 0)
        let text = Array("\(getpid())\n".utf8)
        _ = write(descriptor, text, text.count)
    }
}
