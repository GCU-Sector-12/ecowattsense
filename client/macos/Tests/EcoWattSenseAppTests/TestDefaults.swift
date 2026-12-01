import Foundation

/// A throwaway UserDefaults for one test, so a test never touches the real settings.
///
/// The settings of a test live in a folder of their own in the temporary directory (a suite named with an
/// absolute path keeps its file there), and the folder is removed when the test run ends. They never go to
/// ~/Library/Preferences. A suite with a plain name did: every test left a file there, hundreds of them.
func freshDefaults() -> UserDefaults {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ews-defaults-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    TestCleanup.rememberFolder(folder.path)
    return UserDefaults(suiteName: folder.appendingPathComponent("settings").path)!
}

/// Remembers the folders the tests made and removes them when the process ends (the test runner ends with `exit`).
enum TestCleanup {
    nonisolated(unsafe) private static var paths: [String] = []
    nonisolated(unsafe) private static var isSet = false
    private static let lock = NSLock()

    static func rememberFolder(_ path: String) {
        lock.lock()
        defer { lock.unlock() }
        paths.append(path)
        guard !isSet else { return }
        isSet = true
        atexit { TestCleanup.removeAll() }
    }

    private static func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        for path in paths { try? FileManager.default.removeItem(atPath: path) }
    }
}
