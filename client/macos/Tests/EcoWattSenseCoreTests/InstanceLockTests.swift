import Foundation
import Testing
@testable import EcoWattSenseCore

private func lockFile() -> URL {
    temporaryDirectory().appendingPathComponent("instance.lock")
}

private func claimed(_ claim: InstanceLock.Claim) -> InstanceLock? {
    guard case .acquired(let lock) = claim else { return nil }
    return lock
}

@Test func theFirstCopyGetsTheLock() {
    let claim = InstanceLock.claim(at: lockFile())

    #expect(claimed(claim) != nil)
}

@Test func aSecondCopyDoesNotGetTheLockWhileTheFirstRuns() {
    let file = lockFile()
    let first = claimed(InstanceLock.claim(at: file))

    let second = InstanceLock.claim(at: file)

    guard case .alreadyRunning = second else {
        Issue.record("Expected alreadyRunning, got \(second)")
        return
    }
    withExtendedLifetime(first) {}
}

@Test func theLockIsGivenBackWhenTheFirstCopyEnds() {
    let file = lockFile()
    var first = claimed(InstanceLock.claim(at: file))
    #expect(first != nil)

    first = nil  // the process ends

    #expect(claimed(InstanceLock.claim(at: file)) != nil)
}

@Test func copiesWithOtherFoldersDoNotMeetEachOther() {
    let one = claimed(InstanceLock.claim(at: lockFile()))
    let two = claimed(InstanceLock.claim(at: lockFile()))

    #expect(one != nil)
    #expect(two != nil)
}

@Test func theFolderIsMadeWhenItIsNotThereYet() {
    let file = temporaryDirectory().appendingPathComponent("new/folder/instance.lock")

    #expect(claimed(InstanceLock.claim(at: file)) != nil)
}

@Test func aLockFileThatCannotBeMadeDoesNotStopTheApp() {
    let claim = InstanceLock.claim(at: URL(fileURLWithPath: "/nonexistent-root-folder/x/instance.lock"))

    guard case .unavailable = claim else {
        Issue.record("Expected unavailable, got \(claim)")
        return
    }
}

@Test func theFileSaysWhichProcessHoldsTheLock() throws {
    let file = lockFile()
    let lock = claimed(InstanceLock.claim(at: file))

    let text = try String(contentsOf: file, encoding: .utf8)

    #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "\(getpid())")
    withExtendedLifetime(lock) {}
}

@Test func theLockFileIsInTheFolderOfTheClientFiles() {
    let files = ClientFiles(directory: URL(fileURLWithPath: "/x/EcoWattSense"))

    #expect(files.instanceLock.path == "/x/EcoWattSense/instance.lock")
}

/// A real second process, not only a second file descriptor in this one.
@Test func aSeparateProcessAlsoDoesNotGetTheLock() throws {
    let file = lockFile()
    let first = claimed(InstanceLock.claim(at: file))
    #expect(first != nil)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    process.arguments = ["-c", "import fcntl,sys\nf=open(sys.argv[1],'a')\ntry:\n fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)\n sys.exit(0)\nexcept OSError:\n sys.exit(7)", file.path]
    try process.run()
    process.waitUntilExit()

    #expect(process.terminationStatus == 7)  // 7 means: it could not lock, as wanted
    withExtendedLifetime(first) {}
}
