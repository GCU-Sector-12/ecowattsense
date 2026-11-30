import Foundation
import Testing
@testable import EcoWattSenseCore

@Test func theDeviceIDIsMadeOnceAndKept() throws {
    let files = ClientFiles(directory: temporaryDirectory())

    let first = try files.deviceID()
    let second = try files.deviceID()

    #expect(first == second)
    #expect(try ClientFiles(directory: files.directory).deviceID() == first)
}

@Test func twoComputersGetTwoIDs() throws {
    let one = try ClientFiles(directory: temporaryDirectory()).deviceID()
    let two = try ClientFiles(directory: temporaryDirectory()).deviceID()

    #expect(one != two)
}

@Test func theDeviceFileHoldsNothingButTheID() throws {
    let files = ClientFiles(directory: temporaryDirectory())
    _ = try files.deviceID()

    let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: files.device)) as? [String: Any])

    #expect(Array(json.keys) == ["device_id"])
}

@Test func theLastServerSettingsAreKeptInAFile() {
    let files = ClientFiles(directory: temporaryDirectory())
    var settings = ServerSettings.standard
    settings.settingsVersion = 9
    settings.reportIntervalSeconds = 120

    files.save(settings)

    #expect(files.loadServerSettings() == settings)
}

@Test func withoutAFileThereAreNoSettings() {
    #expect(ClientFiles(directory: temporaryDirectory()).loadServerSettings() == nil)
}

@Test func theStandardFolderIsInApplicationSupport() {
    #expect(ClientFiles.standard().directory.path.hasSuffix("Application Support/EcoWattSense"))
}

// MARK: - CPU load

@Test func cpuLoadIsTheBusyShareOfTheTicks() {
    // user, system, idle, nice
    let before: [UInt32] = [100, 50, 800, 0]
    let after: [UInt32] = [160, 70, 870, 0]

    // Between: 60 user, 20 system, 70 idle. 80 of 150 ticks were busy.
    let percent = MacActivityProbe.percent(from: before, to: after)

    #expect(abs((percent ?? 0) - 80.0 / 150.0 * 100) < 0.0001)
}

@Test func noTicksBetweenTwoLooksMeansNoAnswer() {
    #expect(MacActivityProbe.percent(from: [1, 2, 3, 4], to: [1, 2, 3, 4]) == nil)
}

@Test func theTickCounterMayWrapAround() {
    let before: [UInt32] = [UInt32.max - 5, 0, 0, 0]
    let after: [UInt32] = [4, 0, 10, 0]

    #expect(MacActivityProbe.percent(from: before, to: after) != nil)
}

// MARK: - The real Mac

@Test func theRealProbeAnswers() {
    let probe = MacActivityProbe()

    #expect(probe.idleSeconds() >= 0)
    #expect(probe.cpuPercentSinceLastCall() == nil)  // the first call only sets the start
    Thread.sleep(forTimeInterval: 0.3)
    let percent = probe.cpuPercentSinceLastCall()
    #expect((0.0...100.0).contains(percent ?? 0))
    _ = probe.screenLocked()
}
