import AppKit
import EcoWattSenseCore
import Foundation

/// The start of the program. Before any window is made, it checks that no other copy runs.
/// If one does, that copy shows its window and this one ends at once.
@main
enum AppEntry {
    @MainActor
    static func main() {
        guard SingleInstance.mayRun(files: ReportingModel.launchFiles()) else { return }
        EcoWattSenseApp.main()
    }
}

/// Only one copy of the app can run for a folder of files (the ID of the computer and the buffer of
/// reports are in it, and two copies would write to the same files). A copy that was started with
/// another folder (`-filesFolder`, see Scripts/first-launch-test.sh) is a different program here.
@MainActor
enum SingleInstance {
    /// Held until the process ends.
    private static var held: InstanceLock?

    /// True when this copy may go on. False when another copy runs: `whenRunning` is then called.
    static func mayRun(files: ClientFiles, whenRunning: @MainActor () -> Void = SingleInstance.showTheRunningCopy) -> Bool {
        switch InstanceLock.claim(at: files.instanceLock) {
        case .acquired(let lock):
            held = lock
            return true
        case .unavailable:
            return true
        case .alreadyRunning:
            whenRunning()
            return false
        }
    }

    /// Like a click on the icon in the Dock: the copy that runs comes to the front, and shows its
    /// window if it was hidden in the menu bar (see `applicationShouldHandleReopen`).
    static func showTheRunningCopy() {
        let me = ProcessInfo.processInfo.processIdentifier
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        guard let other = copies.first(where: { $0.processIdentifier != me }), let url = other.bundleURL else { return }
        let finished = Flag()
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in finished.set() }
        wait(for: finished, seconds: 2)
    }

    /// The program has no run loop yet, so it is turned by hand until the answer comes.
    private static func wait(for flag: Flag, seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while !flag.isSet && Date() < end {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}
