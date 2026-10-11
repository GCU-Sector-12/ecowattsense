import Foundation
import Testing
@testable import EcoWattSenseCore

private let deviceID = UUID(uuidString: "5F0C1E7A-3B9D-4C1E-8A52-0D6E4F7B9A11")!

private struct Setup {
    let engine: SyncEngine
    let api: FakeAPI
    let store: FileReportStore
    let network: FakeNetwork
    let settings: SettingsBox
    let reportNowCalls: Counter
}

private func setup(
    reports: Int = 0,
    online: Bool = true,
    ignoreMonitor: Bool = false,
    files: ClientFiles? = nil
) async -> Setup {
    let api = FakeAPI()
    let store = makeStore()
    for second in 0..<reports { await store.append(makeReport(second)) }
    let network = FakeNetwork(online: online)
    let settings = SettingsBox()
    let calls = Counter()
    let engine = SyncEngine(
        api: api, store: store, monitor: network, settings: settings, deviceID: deviceID, files: files,
        ignoreMonitor: ignoreMonitor, reportNow: { calls.increment() }, now: { testNow }
    )
    return Setup(engine: engine, api: api, store: store, network: network, settings: settings, reportNowCalls: calls)
}

private func command(_ id: Int, _ type: String, _ params: [String: JSONValue] = [:]) -> ServerCommand {
    ServerCommand(id: id, type: type, params: params, expiresAt: testNow.addingTimeInterval(600))
}

// MARK: - Connecting

@Test func onConnectingItPullsTheSettingsFirst() async {
    let run = await setup()
    var served = ServerSettings.standard
    served.settingsVersion = 5
    served.reportIntervalSeconds = 120
    served.poundsPerKilowattHour = 0.31
    run.api.serve(settings: served)

    _ = await run.engine.step()

    #expect(run.api.settingsCalls == 1)
    #expect(run.settings.current.reportIntervalSeconds == 120)
    let state = await run.engine.currentState
    #expect(state.settings.isFromServer)
    #expect(state.settings.pencePerKilowattHour == 31)
}

@Test func theSettingsAreKeptForTheNextStartWhenThereIsNoServer() async throws {
    let files = ClientFiles(directory: temporaryDirectory())
    let run = await setup(files: files)

    _ = await run.engine.step()

    #expect(files.loadServerSettings()?.settingsVersion == 1)
}

@Test func settingsFromAFileAreShownBeforeAnythingIsPulled() async {
    var remembered = ServerSettings.standard
    remembered.settingsVersion = 4
    remembered.poundsPerKilowattHour = 0.31
    let engine = SyncEngine(
        api: FakeAPI(), store: makeStore(), monitor: FakeNetwork(), settings: SettingsBox(server: remembered),
        deviceID: deviceID, reportNow: {}
    )

    let state = await engine.currentState

    #expect(state.settings.isFromServer)
    #expect(state.settings.pencePerKilowattHour == 31)
}

@Test func settingsAreNotPulledAgainWhileAllIsWell() async {
    let run = await setup()

    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.api.settingsCalls == 1)
}

@Test func whenTheServerSaysTheSettingsChangedItPullsThemAgain() async {
    let run = await setup()
    _ = await run.engine.step()
    var changed = ServerSettings.standard
    changed.settingsVersion = 2
    changed.idleThresholdSeconds = 60
    run.api.queuePing(PingAnswer(settingsVersion: 2, commands: []))
    run.api.serve(settings: changed)

    _ = await run.engine.step()

    #expect(run.api.settingsCalls == 2)
    #expect(run.settings.current.idleThresholdSeconds == 60)
}

@Test func afterAFailureTheSettingsArePulledAgain() async {
    let run = await setup()
    _ = await run.engine.step()
    run.api.fail(with: .unreachable)
    _ = await run.engine.step()
    run.api.fail(with: nil)

    _ = await run.engine.step()

    // Once when it first connected. The failing round did not ask (it had them). Once more after the connection came back.
    #expect(run.api.settingsCalls == 2)
}

@Test func theNextRoundComesAfterThePingInterval() async {
    let run = await setup()

    let delay = await run.engine.step()

    #expect(delay == .seconds(60))
    #expect(await run.engine.currentState.status == .connected)
}

// MARK: - Sending

@Test func waitingReportsAreSentAndMarkedAsSent() async {
    let run = await setup(reports: 3)

    _ = await run.engine.step()

    #expect(run.api.batches.map(\.count) == [3])
    #expect(await run.store.counts() == BufferCounts(unsent: 0, sent: 3))
    #expect(await run.engine.currentState.lastSuccess == testNow)
}

@Test func theOldestReportsGoFirstInBatchesOf100() async {
    let run = await setup(reports: 250)

    _ = await run.engine.step()

    #expect(run.api.batches.map(\.count) == [100, 100, 50])
    #expect(run.api.batches[0].first == makeReport(0))
    #expect(run.api.batches[2].last == makeReport(249))
    #expect(await run.store.counts().unsent == 0)
}

@Test func aDuplicateCountsAsSentAndARejectedReportIsNotSentAgain() async {
    let run = await setup(reports: 3)
    run.api.answerReports { _ in
        [
            ReportResult(index: 0, status: .created, error: nil),
            ReportResult(index: 1, status: .duplicate, error: nil),
            ReportResult(index: 2, status: .rejected, error: "state: wrong"),
        ]
    }

    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(await run.store.counts() == BufferCounts(unsent: 0, sent: 2, rejected: 1))
    #expect(run.api.batches.count == 1)
}

@Test func anAnswerThatMissesAReportIsNotTrusted() async {
    let run = await setup(reports: 2)
    run.api.answerReports { _ in [ReportResult(index: 0, status: .created, error: nil)] }

    let delay = await run.engine.step()

    #expect(await run.engine.currentState.status == .failing(.notOurServer))
    #expect(delay == .seconds(10))
    #expect(await run.store.counts().sent == 0)  // nothing is marked, all wait
}

@Test func theNumberOfWaitingReportsGoesWithThePing() async {
    let run = await setup(reports: 0)
    run.api.fail(with: nil)
    await run.store.append(makeReport(1))
    run.api.answerReports { _ in [] }  // the server keeps them unanswered, so they stay unsent

    _ = await run.engine.step()
    run.api.answerReports { FakeAPI.allCreated($0) }
    _ = await run.engine.step()

    #expect(run.api.pings.last?.unsentReports == 0)
    #expect(run.api.pings.last?.deviceID == deviceID)
}

// MARK: - Things going wrong

@Test func reportsWaitWhileTheServerCannotBeReached() async {
    let run = await setup(reports: 3)
    run.api.fail(with: .unreachable)

    _ = await run.engine.step()

    #expect(await run.store.counts().unsent == 3)
    #expect(await run.engine.currentState.status == .failing(.unreachable))
}

@Test func theyAreSentAfterTheConnectionIsBack() async {
    let run = await setup(reports: 3)
    run.api.fail(with: .unreachable)
    _ = await run.engine.step()
    await run.store.append(makeReport(10))
    run.api.fail(with: nil)

    _ = await run.engine.step()

    #expect(run.api.batches.map(\.count) == [4])
    #expect(await run.store.counts() == BufferCounts(unsent: 0, sent: 4))
    #expect(await run.engine.currentState.status == .connected)
}

@Test func theWaitGrowsWhileTheServerStaysAwayAndStartsOverAfterSuccess() async {
    let run = await setup()
    run.api.fail(with: .serverError(status: 502))

    var waits: [Duration] = []
    for _ in 0..<7 { waits.append(await run.engine.step()) }

    #expect(waits == [.seconds(10), .seconds(20), .seconds(40), .seconds(80), .seconds(160), .seconds(300), .seconds(300)])
    run.api.fail(with: nil)
    _ = await run.engine.step()
    run.api.fail(with: .unreachable)
    #expect(await run.engine.step() == .seconds(10))
}

@Test func withoutNetworkItDoesNotTryAtAll() async {
    let run = await setup(reports: 2, online: false)

    let delay = await run.engine.step()

    #expect(run.api.settingsCalls == 0)
    #expect(run.api.batches.isEmpty)
    #expect(await run.engine.currentState.status == .noNetwork)
    #expect(await run.store.counts().unsent == 2)
    #expect(delay == .seconds(30))
}

@Test func whenTheNetworkComesBackItSends() async {
    let run = await setup(reports: 2, online: false)
    _ = await run.engine.step()
    run.network.setOnline(true)

    _ = await run.engine.step()

    #expect(await run.store.counts() == BufferCounts(unsent: 0, sent: 2))
}

@Test func aServerOnThisMacDoesNotNeedTheNetwork() async {
    let run = await setup(reports: 1, online: false, ignoreMonitor: true)

    _ = await run.engine.step()

    #expect(await run.store.counts().sent == 1)
}

@Test func aWifiLoginPageDoesNotMarkAnythingAsSent() async {
    let run = await setup(reports: 2)
    run.api.fail(with: .notOurServer)

    _ = await run.engine.step()

    #expect(await run.engine.currentState.status == .failing(.notOurServer))
    #expect(await run.store.counts().unsent == 2)
}

@Test func maintenanceIsWaitedOutForTheTimeTheServerGives() async {
    let run = await setup()
    run.api.fail(with: .maintenance(retryAfter: 45))
    #expect(await run.engine.step() == .seconds(45))

    run.api.fail(with: .maintenance(retryAfter: nil))
    #expect(await run.engine.step() == .seconds(30))

    run.api.fail(with: .maintenance(retryAfter: 9999))
    #expect(await run.engine.step() == .seconds(300))
    #expect(await run.engine.currentState.status == .failing(.maintenance(retryAfter: 9999)))
}

@Test func tooManyRequestsWaitsAtLeastFiveSeconds() async {
    let run = await setup()
    run.api.fail(with: .tooManyRequests(retryAfter: 1))

    #expect(await run.engine.step() == .seconds(5))
}

@Test func aWrongKeyIsNotRetriedInALoop() async {
    let run = await setup(reports: 1)
    run.api.fail(with: .wrongKey)

    let delay = await run.engine.step()

    #expect(delay == .seconds(300))
    #expect(await run.engine.currentState.status == .failing(.wrongKey))
    #expect(await run.store.counts().unsent == 1)
}

@Test func theStateCarriesTheNumbersTheScreenShows() async {
    let run = await setup(reports: 2)
    run.api.fail(with: .unreachable)

    _ = await run.engine.step()

    let state = await run.engine.currentState
    #expect(state.counts.unsent == 2)
    #expect(state.status.title == "Server unreachable")
}

// MARK: - Commands

@Test func reportNowAsksTheRecorderAndIsAnswered() async {
    let run = await setup()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(7, "report_now")]))

    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.reportNowCalls.value == 1)
    #expect(run.api.pings.last?.acks == [CommandAck(commandID: 7, result: .done)])
}

@Test func theAnswerIsSentOnlyOnce() async {
    let run = await setup()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(7, "report_now")]))

    _ = await run.engine.step()
    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.api.pings.map(\.acks.count) == [0, 1, 0])
}

@Test func aCommandThatComesAgainIsNotRunTwice() async {
    let run = await setup()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(7, "report_now")]))
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(7, "report_now")]))

    _ = await run.engine.step()
    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.reportNowCalls.value == 1)
    #expect(run.api.pings.last?.acks == [CommandAck(commandID: 7, result: .done)])
}

@Test func setIntervalChangesTheReportInterval() async {
    let run = await setup()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(1, "set_interval", ["report_interval_seconds": .number(60)])]))

    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.settings.current.reportIntervalSeconds == 60)
    #expect(run.api.pings.last?.acks == [CommandAck(commandID: 1, result: .done)])
}

@Test func setIntervalWithNonsenseFails() async {
    let run = await setup()
    let bad: [[String: JSONValue]] = [[:], ["report_interval_seconds": .number(0)], ["report_interval_seconds": .number(2.5)], ["report_interval_seconds": .string("60")], ["report_interval_seconds": .number(999_999)]]
    for (index, params) in bad.enumerated() {
        run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(index, "set_interval", params)]))
    }

    for _ in 0...bad.count { _ = await run.engine.step() }

    let answers = run.api.pings.flatMap(\.acks)
    #expect(answers.count == bad.count)
    #expect(answers.allSatisfy { $0.result == .failed })
    #expect(run.settings.current.reportIntervalSeconds == 300)
}

@Test func anUnknownCommandIsAnsweredAsUnsupported() async {
    let run = await setup()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(3, "format_disk")]))

    _ = await run.engine.step()
    _ = await run.engine.step()

    #expect(run.api.pings.last?.acks == [CommandAck(commandID: 3, result: .unsupported)])
}

@Test func clearBufferEmptiesTheBuffer() async {
    let run = await setup(reports: 2)
    run.api.fail(with: nil)
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(4, "clear_buffer")]))

    _ = await run.engine.step()

    #expect(await run.store.counts() == BufferCounts())
    #expect(await run.engine.currentState.counts == BufferCounts())
}

@Test func flushBufferSendsWhatWaits() async {
    let run = await setup()
    _ = await run.engine.step()
    await run.store.append(makeReport(99))
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(5, "flush_buffer")]))

    _ = await run.engine.step()  // the report was sent at the start of this round, the command runs after

    #expect(await run.store.counts().unsent == 0)
    _ = await run.engine.step()
    #expect(run.api.pings.last?.acks == [CommandAck(commandID: 5, result: .done)])
}

@Test func pullSettingsPullsThem() async {
    let run = await setup()
    _ = await run.engine.step()
    run.api.queuePing(PingAnswer(settingsVersion: 1, commands: [command(6, "pull_settings")]))

    _ = await run.engine.step()

    #expect(run.api.settingsCalls == 2)
}

// MARK: - Waking

@Test func aWakeCallEndsTheWait() async {
    let run = await setup()
    let task = Task { await run.engine.run() }
    #expect(await eventually { await run.engine.currentState.status == .connected })
    await run.store.append(makeReport(1))

    run.engine.wake()

    #expect(await eventually { await run.store.counts().sent == 1 })
    task.cancel()
}

@Test func aWakeCallStartsOneRoundAndNoSecondRoundFollowsIt() async {
    let run = await setup()
    let task = Task { await run.engine.run() }
    #expect(await eventually { await run.engine.currentState.status == .connected })
    await run.store.append(makeReport(1))

    run.engine.wake()

    #expect(await eventually { await run.store.counts().sent == 1 })
    // The wake stops the timer of the wait. The stopped timer must not wake the engine once more.
    try? await Task.sleep(for: .milliseconds(300))
    task.cancel()
    await task.value
    // One ping of the first round and one of the round the wake started.
    #expect(run.api.pings.count == 2)
}

@Test func cancellingStopsTheLoopAtOnce() async {
    let run = await setup()
    let task = Task { await run.engine.run() }
    #expect(await eventually { await run.engine.currentState.status == .connected })

    task.cancel()

    await task.value
}
