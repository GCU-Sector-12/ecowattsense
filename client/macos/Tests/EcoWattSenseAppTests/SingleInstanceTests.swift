import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private func newFiles() -> ClientFiles {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ews-single-\(UUID().uuidString)")
    TestCleanup.rememberFolder(folder.path)
    return ClientFiles(directory: folder)
}

@MainActor @Test func theFirstCopyMayRunAndTheSecondMayNot() {
    let files = newFiles()
    var shown = 0

    let first = SingleInstance.mayRun(files: files, whenRunning: { shown += 1 })
    let second = SingleInstance.mayRun(files: files, whenRunning: { shown += 1 })

    #expect(first)
    #expect(!second)
    #expect(shown == 1)  // only the second one asks the first to show itself
}

@MainActor @Test func theFirstCopyDoesNotDisturbAnyone() {
    var shown = 0

    _ = SingleInstance.mayRun(files: newFiles(), whenRunning: { shown += 1 })

    #expect(shown == 0)
}

@MainActor @Test func aCopyWithOtherFilesIsAnotherProgram() {
    let one = SingleInstance.mayRun(files: newFiles(), whenRunning: {})
    let two = SingleInstance.mayRun(files: newFiles(), whenRunning: {})

    #expect(one)
    #expect(two)
}

@MainActor @Test func withoutALockFileTheAppStillRuns() {
    let files = ClientFiles(directory: URL(fileURLWithPath: "/nonexistent-root-folder/EcoWattSense"))

    let mayRun = SingleInstance.mayRun(files: files, whenRunning: {})

    #expect(mayRun)
}
