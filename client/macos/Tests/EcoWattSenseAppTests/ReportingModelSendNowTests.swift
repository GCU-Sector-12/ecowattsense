// ReportingModelSendNowTests.swift: "Send now" goes through the reporting model to the sender, and the model says
// whether the button can work (`canSend`) and which thresholds are in force (`settingsInForce`).
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private final class OneSecret: SecretStore, @unchecked Sendable {
    func read() -> String? { "k" }
    func save(_ secret: String) throws {}
    func remove() {}
}

/// A sender that answers Send now with a fixed result and counts the calls.
@MainActor
private final class AnsweringSender: ReportSending {
    var isRunning = false
    var calls = 0
    let answer: SendNowResult

    init(answer: SendNowResult) { self.answer = answer }

    func start(baseURL: URL, key: String, overrides: LocalOverrides, deviceName: String?) throws { isRunning = true }
    func setDeviceName(_ name: String?) {}
    func stop() { isRunning = false }
    func feed(_ snapshot: SystemPowerSnapshot) {}
    func willSleep() {}

    func sendNow() async -> SendNowResult {
        calls += 1
        return answer
    }
}

/// A sender with no `sendNow` of its own, like the doubles of the older tests.
@MainActor
private final class PlainSender: ReportSending {
    var isRunning = false
    func start(baseURL: URL, key: String, overrides: LocalOverrides, deviceName: String?) throws { isRunning = true }
    func setDeviceName(_ name: String?) {}
    func stop() { isRunning = false }
    func feed(_ snapshot: SystemPowerSnapshot) {}
    func willSleep() {}
}

/// A files folder of its own, so a test never reads the real one.
private func emptyFiles() -> ClientFiles {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ews-files-\(UUID().uuidString)", isDirectory: true)
    TestCleanup.rememberFolder(folder.path)
    return ClientFiles(directory: folder)
}

@MainActor
private func makeModel(sender: ReportSending, isDemo: Bool = false, files: ClientFiles = emptyFiles()) -> (ReportingModel, AppSettings) {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    let model = ReportingModel(
        settings: settings, secrets: OneSecret(), environment: [:], isDemo: isDemo, files: files,
        makeSender: { _ in sender })
    return (model, settings)
}

@MainActor private func turnOn(_ settings: AppSettings, _ model: ReportingModel) {
    settings.sendReports = true
    settings.serverURL = "https://ews.example.com"
    settings.serverKeySaved = true
    model.apply()
}

@MainActor @Test func sendNowWithSendingOffDoesNothingAndSaysNotRunning() async {
    let sender = AnsweringSender(answer: .tried(waiting: 0))
    let (model, _) = makeModel(sender: sender)
    #expect(await model.sendNow() == .notRunning)
    #expect(sender.calls == 0)
    #expect(!model.canSend)
}

@MainActor @Test func sendNowWithSendingOnAsksTheSenderOnce() async {
    let sender = AnsweringSender(answer: .tried(waiting: 2))
    let (model, settings) = makeModel(sender: sender)
    turnOn(settings, model)
    #expect(model.canSend)
    #expect(await model.sendNow() == .tried(waiting: 2))
    #expect(sender.calls == 1)
}

@MainActor @Test func theButtonCannotWorkWithoutAKeyOrInDemoMode() async {
    let (noKey, noKeySettings) = makeModel(sender: AnsweringSender(answer: .tried(waiting: 0)))
    noKeySettings.sendReports = true
    noKeySettings.serverURL = "https://ews.example.com"
    noKey.apply()
    #expect(!noKey.canSend)

    let (demo, demoSettings) = makeModel(sender: AnsweringSender(answer: .tried(waiting: 0)), isDemo: true)
    turnOn(demoSettings, demo)
    #expect(!demo.canSend)
    #expect(await demo.sendNow() == .notRunning)
}

@MainActor @Test func aSenderWithoutItsOwnSendNowSaysNotRunning() async {
    let (model, settings) = makeModel(sender: PlainSender())
    turnOn(settings, model)
    #expect(await model.sendNow() == .notRunning)
}

@MainActor @Test func theThresholdsInForceAreTheStandardOnesUntilTheServerGivesOthers() {
    let (model, _) = makeModel(sender: AnsweringSender(answer: .tried(waiting: 0)))
    #expect(model.settingsInForce.idleThresholdSeconds == ServerSettings.standard.idleThresholdSeconds)
    #expect(model.settingsInForce.unusedThresholdSeconds == ServerSettings.standard.unusedThresholdSeconds)
}

@MainActor @Test func theThresholdsInForceAreTheLastOnesTheServerGaveWhenSendingIsOff() {
    let files = emptyFiles()
    var given = ServerSettings.standard
    given.settingsVersion = 3
    given.idleThresholdSeconds = 120
    given.unusedThresholdSeconds = 240
    files.save(given)
    let (model, _) = makeModel(sender: AnsweringSender(answer: .tried(waiting: 0)), files: files)
    #expect(model.settingsInForce.idleThresholdSeconds == 120)
    #expect(model.settingsInForce.unusedThresholdSeconds == 240)
}
