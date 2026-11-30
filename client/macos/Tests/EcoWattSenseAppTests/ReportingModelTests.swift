import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

/// A Keychain that is only in memory. The tests never touch the real one.
private final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var secret: String?

    init(_ secret: String? = nil) { self.secret = secret }

    func read() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return secret
    }

    func save(_ secret: String) throws {
        lock.lock()
        defer { lock.unlock() }
        self.secret = secret
    }

    func remove() {
        lock.lock()
        defer { lock.unlock() }
        secret = nil
    }
}

@MainActor
private final class FakeSender: ReportSending {
    struct Start: Equatable {
        let url: URL
        let key: String
        let overrides: LocalOverrides
        let deviceName: String?
    }

    var isRunning = false
    private(set) var starts: [Start] = []
    private(set) var stops = 0
    private(set) var fed = 0
    private(set) var sleeps = 0
    var failure: Error?

    private(set) var names: [String?] = []

    func start(baseURL: URL, key: String, overrides: LocalOverrides, deviceName: String?) throws {
        if let failure { throw failure }
        starts.append(Start(url: baseURL, key: key, overrides: overrides, deviceName: deviceName))
        isRunning = true
    }

    func setDeviceName(_ name: String?) { names.append(name) }

    func stop() {
        stops += 1
        isRunning = false
    }

    func feed(_ snapshot: SystemPowerSnapshot) { fed += 1 }
    func willSleep() { sleeps += 1 }
}

private struct Harness {
    let model: ReportingModel
    let settings: AppSettings
    let sender: FakeSender
    let secrets: MemorySecrets
    let report: () -> (@Sendable (SyncState) -> Void)?
}

@MainActor
private func harness(
    defaults: UserDefaults = freshDefaults(),
    secret: String? = nil,
    environment: [String: String] = [:],
    isDemo: Bool = false,
    overrides: LocalOverrides = LocalOverrides(),
    tester: @escaping (URL, String) async -> Result<ServerSettings, ServerError> = { _, _ in .failure(.unreachable) }
) -> Harness {
    let settings = AppSettings(defaults: defaults, loginItem: FakeLoginItem())
    let sender = FakeSender()
    let secrets = MemorySecrets(secret)
    let handler = Box<@Sendable (SyncState) -> Void>()
    let model = ReportingModel(
        settings: settings, secrets: secrets, environment: environment, overrides: overrides, isDemo: isDemo,
        makeSender: { onChange in
            handler.value = onChange
            return sender
        },
        tester: tester
    )
    return Harness(model: model, settings: settings, sender: sender, secrets: secrets, report: { handler.value })
}

private final class Box<Value>: @unchecked Sendable {
    var value: Value?
}

@MainActor private func turnOn(_ run: Harness, address: String = "https://ews.example.com") {
    run.settings.sendReports = true
    run.settings.serverURL = address
}

// MARK: - When it sends

@MainActor @Test func nothingIsSentUntilTheUserTurnsItOn() {
    let run = harness(secret: "k", environment: [:])
    run.settings.serverURL = "https://ews.example.com"
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
    #expect(!run.model.enabled)
    #expect(run.model.statusTitle == "Off")
}

@MainActor @Test func withAnAddressAndAKeyItStartsSending() {
    let run = harness(secret: "the-key")
    turnOn(run)
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts == [.init(url: URL(string: "https://ews.example.com")!, key: "the-key", overrides: LocalOverrides(), deviceName: nil)])
    #expect(run.model.enabled)
    #expect(run.model.problem == nil)
}

@MainActor @Test func withoutAnAddressItSaysSo() {
    let run = harness(secret: "k")
    run.settings.sendReports = true
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
    #expect(run.model.problem == "Enter the address of the server.")
    #expect(run.model.statusTitle == "Not set up")
}

@MainActor @Test func theKeyIsNeverSentOverPlainHTTPToTheInternet() {
    let run = harness(secret: "k")
    turnOn(run, address: "http://ews.example.com")
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
    #expect(run.model.problem?.contains("https://") == true)
}

@MainActor @Test func httpIsFineForThisMac() {
    let run = harness(secret: "k")
    turnOn(run, address: "http://127.0.0.1:8000")
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.first?.url.absoluteString == "http://127.0.0.1:8000")
}

@MainActor @Test func withoutAKeyItAsksForOne() {
    let run = harness()
    turnOn(run)

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
    #expect(run.model.problem?.contains("key") == true)
}

@MainActor @Test func aKeyThatWasRemovedFromTheKeychainIsNotInventedFromTheFlag() {
    let run = harness(secret: nil)
    turnOn(run)
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
}

@MainActor @Test func theKeychainIsNotReadWhenNoKeyIsSaved() {
    // serverKeySaved is false, so the key in the store is not touched, and not asked for.
    let run = harness(secret: "hidden")
    turnOn(run)

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
}

@MainActor @Test func theEnvironmentKeyWinsAndNeedsNoKeychain() {
    let run = harness(secret: "from-keychain", environment: [ReportingModel.environmentKeyName: "from-environment"])
    turnOn(run)

    run.model.apply()

    #expect(run.sender.starts.first?.key == "from-environment")
}

@MainActor @Test func theDemoNeverSends() {
    let run = harness(secret: "k", isDemo: true)
    turnOn(run)
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.isEmpty)
    #expect(!run.model.enabled)
}

@MainActor @Test func launchOverridesGoToTheSender() {
    let run = harness(secret: "k", overrides: LocalOverrides(reportIntervalSeconds: 10, pingIntervalSeconds: 5))
    turnOn(run)
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.first?.overrides == LocalOverrides(reportIntervalSeconds: 10, pingIntervalSeconds: 5))
}

@MainActor @Test func turningItOffStopsTheSending() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.settings.sendReports = false
    run.model.apply()

    #expect(run.sender.stops == 1)
    #expect(!run.sender.isRunning)
    #expect(run.model.statusTitle == "Off")
}

@MainActor @Test func aNewAddressStartsAgainWithTheNewAddress() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.settings.serverURL = "https://other.example.com"
    run.model.apply()

    #expect(run.sender.starts.map(\.url.absoluteString) == ["https://ews.example.com", "https://other.example.com"])
}

@MainActor @Test func aSenderThatCannotStartShowsWhy() {
    let run = harness(secret: "k")
    run.sender.failure = SecretStoreError(status: -25293)
    turnOn(run)
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.model.problem != nil)
}

// MARK: - The key

@MainActor @Test func savingTheKeyKeepsItInTheKeychainAndStartsSending() {
    let run = harness()
    turnOn(run)

    run.model.saveKey("  pasted-key \n")

    #expect(run.secrets.read() == "pasted-key")
    #expect(run.settings.serverKeySaved)
    #expect(run.sender.starts.first?.key == "pasted-key")
}

@MainActor @Test func theKeyIsNotWrittenToTheSettings() {
    let defaults = freshDefaults()
    let run = harness(defaults: defaults)
    turnOn(run)

    run.model.saveKey("topsecret-value")

    let storedTexts = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
    #expect(!storedTexts.contains("topsecret-value"))
    #expect(run.secrets.read() == "topsecret-value")
}

@MainActor @Test func anEmptyKeyIsNotSaved() {
    let run = harness()

    run.model.saveKey("   ")

    #expect(run.secrets.read() == nil)
    #expect(!run.settings.serverKeySaved)
}

@MainActor @Test func removingTheKeyStopsTheSending() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.model.removeKey()

    #expect(run.secrets.read() == nil)
    #expect(!run.settings.serverKeySaved)
    #expect(!run.sender.isRunning)
}

// MARK: - Files for a first start

@MainActor @Test func theFilesAreInApplicationSupportUnlessAFolderIsGiven() {
    #expect(ReportingModel.files(from: [:]).directory == ClientFiles.standard().directory)
    #expect(ReportingModel.files(from: ["filesFolder": ""]).directory == ClientFiles.standard().directory)
}

@MainActor @Test func aFolderFromTheLaunchFlagIsUsed() {
    let files = ReportingModel.files(from: ["filesFolder": "/tmp/first-start"])

    #expect(files.directory.path == "/tmp/first-start")
    #expect(files.reports.path == "/tmp/first-start/reports.json")
}

// MARK: - The name of this Mac

@MainActor @Test func theNameGoesToTheSenderAtStart() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.settings.deviceName = "Lab 1 PC 03"

    run.model.apply()

    #expect(run.sender.starts.first?.deviceName == "Lab 1 PC 03")
}

@MainActor @Test func noNameMeansNilForTheSender() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true

    run.model.apply()

    #expect(run.sender.starts.first?.deviceName == nil)
}

@MainActor @Test func savingTheNameKeepsItCleanedAndSendsIt() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.model.saveDeviceName("  Lab 1 PC 03 \n")

    #expect(run.settings.deviceName == "Lab 1 PC 03")
    #expect(run.sender.names == ["Lab 1 PC 03"])
}

@MainActor @Test func savingAnEmptyNameRemovesTheName() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.settings.deviceName = "Old"
    run.model.apply()

    run.model.saveDeviceName("   ")

    #expect(run.settings.deviceName == "")
    #expect(run.sender.names == [nil])
}

@MainActor @Test func theNameCanBeSavedBeforeSendingIsOn() {
    let run = harness(secret: "k")

    run.model.saveDeviceName("Lab 1")

    #expect(run.settings.deviceName == "Lab 1")
    #expect(run.sender.names.isEmpty)  // no sender yet: it goes with the first start

    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()
    #expect(run.sender.starts.first?.deviceName == "Lab 1")
}

@MainActor private func registeredState(name: String?, refused: Bool = false) -> SyncState {
    var state = SyncState()
    state.status = .connected
    state.isRegistered = !refused
    state.nameOnServer = refused ? nil : name
    state.nameRefused = refused
    return state
}

@MainActor @Test func theNameStatusFollowsWhatTheServerConfirmed() async {
    let run = harness(secret: "k")
    #expect(run.model.deviceNameStatus == "Sent when sending is on.")

    turnOn(run)
    run.settings.serverKeySaved = true
    run.settings.deviceName = "Lab 1"
    run.model.apply()
    #expect(run.model.deviceNameStatus == "Not sent yet.")

    run.report()?(registeredState(name: "Lab 1"))
    #expect(await eventually { run.model.deviceNameStatus == "Sent to the server." })

    run.settings.deviceName = "Lab 2"  // changed, not confirmed yet
    #expect(run.model.deviceNameStatus == "Not sent yet.")
}

@MainActor @Test func aRefusedNameIsSaid() async {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.settings.deviceName = "Bad"
    run.model.apply()

    run.report()?(registeredState(name: "Bad", refused: true))

    #expect(await eventually { run.model.deviceNameStatus == "The server refused this name." })
}

@MainActor @Test func registeredWithoutANameIsSaid() async {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.report()?(registeredState(name: nil))

    #expect(await eventually { run.model.deviceNameStatus == "Registered without a name." })
}

// MARK: - The live source

@MainActor @Test func readingsGoToTheSenderOnlyWhenThereIsOne() {
    let off = harness()
    let snapshot = SystemPowerSnapshot(state: .battery, systemLoadMilliwatts: 1, batteryMilliwatts: 0, adapterInputMilliwatts: 0, adapterLossMilliwatts: 0, batteryPercent: 50)
    off.model.feed(snapshot)
    #expect(off.sender.fed == 0)

    let on = harness(secret: "k")
    turnOn(on)
    on.settings.serverKeySaved = true
    on.model.apply()
    on.model.feed(snapshot)
    #expect(on.sender.fed == 1)
}

// MARK: - What the screen shows

@MainActor private func serverState(pence: Double, version: Int = 3, status: SyncStatus = .connected) -> SyncState {
    var state = SyncState()
    state.status = status
    state.settings.settingsVersion = version
    state.settings.poundsPerKilowattHour = pence / 100
    return state
}

@MainActor @Test func theServersPriceWinsWhileSendingIsOn() async {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.report()?(serverState(pence: 31))

    #expect(await eventually { run.model.usesServerPrice })
    #expect(abs(run.model.pencePerKilowattHour(local: 25) - 31) < 0.0001)
}

@MainActor @Test func theLocalPriceIsUsedWhenNoServerEverGaveOne() async {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.report()?(serverState(pence: 25, version: 0))
    try? await Task.sleep(for: .milliseconds(50))

    #expect(!run.model.usesServerPrice)
    #expect(run.model.pencePerKilowattHour(local: 27) == 27)
}

@MainActor @Test func theLocalPriceIsUsedWhenSendingIsOff() async {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()
    run.report()?(serverState(pence: 31))
    #expect(await eventually { run.model.usesServerPrice })

    run.settings.sendReports = false
    run.model.apply()

    #expect(run.model.pencePerKilowattHour(local: 27) == 27)
}

@MainActor @Test func theStatusFollowsTheConnection() async {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    run.report()?(serverState(pence: 25, status: .failing(.maintenance(retryAfter: nil))))

    #expect(await eventually { run.model.statusTitle == "Maintenance" })
    #expect(run.model.statusDetail == "The server is in maintenance.")
    #expect(run.model.symbol == "exclamationmark.icloud")
}

@MainActor @Test func theCloudsMatchTheStates() {
    let run = harness(secret: "k")
    turnOn(run)
    run.settings.serverKeySaved = true
    run.model.apply()

    #expect(run.model.symbol == "icloud")  // connecting or not yet started
}

// MARK: - Test connection

@MainActor @Test func theTestShowsWhatTheServerSaid() async {
    var served = ServerSettings.standard
    served.reportIntervalSeconds = 120
    let run = harness(secret: "k", tester: { _, _ in .success(served) })
    turnOn(run)
    run.settings.serverKeySaved = true

    await run.model.testConnection()

    #expect(run.model.testResult == "Connected. Reports every 120 s.")
    #expect(!run.model.isTesting)
}

@MainActor @Test func theTestShowsWhyItFailed() async {
    let run = harness(secret: "k", tester: { _, _ in .failure(.notOurServer) })
    turnOn(run)
    run.settings.serverKeySaved = true

    await run.model.testConnection()

    #expect(run.model.testResult == ServerError.notOurServer.message)
}

@MainActor @Test func theTestAsksForAKeyWhenThereIsNone() async {
    let run = harness()
    turnOn(run)

    await run.model.testConnection()

    #expect(run.model.testResult?.contains("key") == true)
}

@MainActor @Test func theTestUsesTheAddressAndTheKeyItWasGiven() async {
    let seen = Box<(URL, String)>()
    let run = harness(secret: "k", tester: { url, key in
        seen.value = (url, key)
        return .failure(.unreachable)
    })
    turnOn(run, address: "http://localhost:8000")
    run.settings.serverKeySaved = true

    await run.model.testConnection()

    #expect(seen.value?.0.absoluteString == "http://localhost:8000")
    #expect(seen.value?.1 == "k")
}

/// Waits for something that arrives on the main actor a moment later.
@MainActor private func eventually(timeout: TimeInterval = 2, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
