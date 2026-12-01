import Foundation
import Testing
@testable import EcoWattSenseCore

private let deviceID = UUID(uuidString: "5F0C1E7A-3B9D-4C1E-8A52-0D6E4F7B9A11")!

private struct Setup {
    let engine: SyncEngine
    let api: FakeAPI
    let store: FileReportStore
    let settings: SettingsBox
    let confirmed: MemoryRegistration
}

/// Keeps what the server confirmed, in memory.
private final class MemoryRegistration: RegistrationStore, @unchecked Sendable {
    private let lock = NSLock()
    private var registration: AcknowledgedRegistration?

    init(_ registration: AcknowledgedRegistration? = nil) { self.registration = registration }

    func load() -> AcknowledgedRegistration? {
        lock.lock()
        defer { lock.unlock() }
        return registration
    }

    func save(_ registration: AcknowledgedRegistration?) {
        lock.lock()
        defer { lock.unlock() }
        self.registration = registration
    }
}

private func setup(name: String? = nil, confirmed: AcknowledgedRegistration? = nil, reports: Int = 0) async -> Setup {
    let api = FakeAPI()
    let store = makeStore()
    for second in 0..<reports { await store.append(makeReport(second)) }
    let settings = SettingsBox()
    settings.setDeviceName(name)
    let memory = MemoryRegistration(confirmed)
    let engine = SyncEngine(
        api: api, store: store, monitor: FakeNetwork(), settings: settings, deviceID: deviceID,
        registrations: memory, reportNow: {}, now: { testNow }
    )
    return Setup(engine: engine, api: api, store: store, settings: settings, confirmed: memory)
}

@Test func atTheFirstConnectionTheComputerIsRegisteredWithItsName() async {
    let run = await setup(name: "Lab 1 PC 03")

    _ = await run.engine.step()

    #expect(run.api.registrations == [DeviceRegistration(deviceName: "Lab 1 PC 03")])
    let state = await run.engine.currentState
    #expect(state.isRegistered)
    #expect(state.nameOnServer == "Lab 1 PC 03")
    #expect(!state.nameRefused)
}

@Test func withoutANameItIsRegisteredWithoutOne() async {
    let run = await setup(name: nil)

    _ = await run.engine.step()

    #expect(run.api.registrations == [DeviceRegistration(deviceName: nil)])
    #expect(await run.engine.currentState.nameOnServer == nil)
    #expect(await run.engine.currentState.isRegistered)
}

@Test func theNameIsNotSentAgainWhileItStaysTheSame() async {
    let run = await setup(name: "Lab 1 PC 03")

    _ = await run.engine.step()
    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.api.registrations.count == 1)
}

@Test func aNewNameIsSentAtTheNextRound() async {
    let run = await setup(name: "Old")
    _ = await run.engine.step()

    run.settings.setDeviceName("New")
    _ = await run.engine.step()

    #expect(run.api.registrations.map(\.deviceName) == ["Old", "New"])
    #expect(await run.engine.currentState.nameOnServer == "New")
}

@Test func removingTheNameSendsNull() async {
    let run = await setup(name: "Old")
    _ = await run.engine.step()

    run.settings.setDeviceName("")
    _ = await run.engine.step()

    #expect(run.api.registrations.map(\.deviceName) == ["Old", nil])
}

@Test func savingTheSameNameAgainSendsItAgain() async {
    let run = await setup(name: "Lab 1")
    _ = await run.engine.step()

    await run.engine.nameSaved()
    _ = await run.engine.step()

    #expect(run.api.registrations.count == 2)
}

@Test func aRestartDoesNotSendAConfirmedNameAgain() async {
    let run = await setup(name: "Lab 1", confirmed: AcknowledgedRegistration(name: "Lab 1"))

    _ = await run.engine.step()

    #expect(run.api.registrations.isEmpty)
    #expect(await run.engine.currentState.isRegistered)
    #expect(await run.engine.currentState.nameOnServer == "Lab 1")
}

@Test func theConfirmationIsKeptForTheNextStart() async {
    let run = await setup(name: "Lab 1")

    _ = await run.engine.step()

    #expect(run.confirmed.load() == AcknowledgedRegistration(name: "Lab 1"))
}

@Test func aNameChangedWhileTheAppWasOffIsSentAtTheNextStart() async {
    let run = await setup(name: "Changed", confirmed: AcknowledgedRegistration(name: "Before"))

    _ = await run.engine.step()

    #expect(run.api.registrations.map(\.deviceName) == ["Changed"])
}

@Test func whenTheServerCannotBeReachedTheNameIsSentLater() async {
    let run = await setup(name: "Lab 1")
    run.api.fail(with: .unreachable)

    _ = await run.engine.step()
    #expect(run.api.registrations.isEmpty)
    #expect(await run.engine.currentState.isRegistered == false)
    #expect(run.confirmed.load() == nil)

    run.api.fail(with: nil)
    _ = await run.engine.step()
    #expect(run.api.registrations.map(\.deviceName) == ["Lab 1"])
}

@Test func aNameTheServerRefusesIsNotSentAgainAndTheReportsGoOn() async {
    let run = await setup(name: "Bad name", reports: 2)
    run.api.failRegistration(with: .rejected)

    _ = await run.engine.step()
    _ = await run.engine.step()

    let state = await run.engine.currentState
    #expect(state.nameRefused)
    #expect(!state.isRegistered)
    #expect(state.status == .connected)
    #expect(await run.store.counts().sent == 2)
    #expect(run.confirmed.load() == nil)
}

@Test func aRefusedNameIsTriedAgainOnceTheUserChangesIt() async {
    let run = await setup(name: "Bad name")
    run.api.failRegistration(with: .rejected)
    _ = await run.engine.step()

    run.api.failRegistration(with: nil)
    run.settings.setDeviceName("Good name")
    _ = await run.engine.step()

    let state = await run.engine.currentState
    #expect(!state.nameRefused)
    #expect(state.nameOnServer == "Good name")
}

@Test func theSameRefusedNameSavedAgainIsTriedAgain() async {
    let run = await setup(name: "Bad name")
    run.api.failRegistration(with: .rejected)
    _ = await run.engine.step()
    run.api.failRegistration(with: nil)

    await run.engine.nameSaved()
    _ = await run.engine.step()

    #expect(await run.engine.currentState.nameOnServer == "Bad name")
}

@Test func theNameGoesBeforeTheReports() async {
    let run = await setup(name: "Lab 1", reports: 1)

    _ = await run.engine.step()

    #expect(run.api.registrations.count == 1)
    #expect(run.api.batches.count == 1)
}

// MARK: - The server lost the registration

@Test func whenTheServerSaysItDoesNotKnowUsTheNameIsSentAgain() async {
    let run = await setup(name: "My mac")
    _ = await run.engine.step()
    #expect(run.api.registrations.count == 1)

    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [], registered: false))
    _ = await run.engine.step()

    #expect(run.api.registrations.map(\.deviceName) == ["My mac", "My mac"])
    let state = await run.engine.currentState
    #expect(state.isRegistered)
    #expect(state.nameOnServer == "My mac")
}

@Test func anAnswerThatSaysWeAreRegisteredChangesNothing() async {
    let run = await setup(name: "My mac")
    _ = await run.engine.step()

    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [], registered: true))
    _ = await run.engine.step()

    #expect(run.api.registrations.count == 1)
}

@Test func anOlderServerThatDoesNotSayAnythingChangesNothing() async {
    let run = await setup(name: "My mac")
    _ = await run.engine.step()

    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [], registered: nil))
    _ = await run.engine.step()

    #expect(run.api.registrations.count == 1)
}

@Test func aRefusedNameIsNotSentAgainWhenTheServerSaysItIsNotRegistered() async {
    let run = await setup(name: "Bad")
    run.api.failRegistration(with: .rejected)
    _ = await run.engine.step()

    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [], registered: false))
    _ = await run.engine.step()

    #expect(run.api.registrations.isEmpty)
    #expect(await run.engine.currentState.nameRefused)
}

@Test func theNameIsSentAgainAfterARestartToo() async {
    // The Mac believed it was registered (a file says so). The first ping tells the truth.
    let run = await setup(name: "My mac", confirmed: AcknowledgedRegistration(name: "My mac"))
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [], registered: false))

    _ = await run.engine.step()

    #expect(run.api.registrations.map(\.deviceName) == ["My mac"])
}

@Test func theNewConfirmationIsKept() async {
    let run = await setup(name: "My mac")
    _ = await run.engine.step()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [], registered: false))

    _ = await run.engine.step()

    #expect(run.confirmed.load() == AcknowledgedRegistration(name: "My mac"))
}
