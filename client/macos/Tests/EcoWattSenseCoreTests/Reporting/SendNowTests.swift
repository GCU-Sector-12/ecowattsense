import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of "Send now": SyncEngine.sendNow() and ReportingService.sendNow(). The clock is a fake one, so no test waits 30 seconds.

private let deviceID = UUID(uuidString: "5F0C1E7A-3B9D-4C1E-8A52-0D6E4F7B9A11")!

private struct Setup {
    let engine: SyncEngine
    let api: FakeAPI
    let store: FileReportStore
    let clock: FakeClock
    let reportNowCalls: Counter
}

private func setup(reports: Int = 0) async -> Setup {
    let api = FakeAPI()
    let store = makeStore()
    for second in 0..<reports { await store.append(makeReport(second)) }
    let clock = FakeClock()
    let calls = Counter()
    let engine = SyncEngine(
        api: api, store: store, monitor: FakeNetwork(), settings: SettingsBox(), deviceID: deviceID,
        reportNow: { calls.increment() }, now: { clock.now }
    )
    return Setup(engine: engine, api: api, store: store, clock: clock, reportNowCalls: calls)
}

// MARK: - One try

@Test func sendNowSendsTheWaitingReportsAtOnce() async {
    let run = await setup(reports: 3)

    let result = await run.engine.sendNow()

    #expect(result == .tried(waiting: 0))
    #expect(run.api.batches.map(\.count) == [3])
    #expect(await run.store.counts() == BufferCounts(unsent: 0, sent: 3))
    #expect(await run.engine.currentState.lastSuccess == testNow)
}

@Test func anAnswerThatMissesAReportFailsTheTryAndKeepsAllReports() async {
    let run = await setup(reports: 3)
    run.api.answerReports { _ in [ReportResult(index: 0, status: .created, error: nil)] }

    let result = await run.engine.sendNow()

    #expect(result == .failed(.notOurServer))
    #expect(await run.store.counts().unsent == 3)
}

@Test func sendNowSendsOldestFirstInBatchesOf100() async {
    let run = await setup(reports: 250)

    let result = await run.engine.sendNow()

    #expect(result == .tried(waiting: 0))
    #expect(run.api.batches.map(\.count) == [100, 100, 50])
}

@Test func sendNowDoesNotPingAndDoesNotAskForAReport() async {
    let run = await setup(reports: 2)

    _ = await run.engine.sendNow()

    #expect(run.api.pings.isEmpty)
    #expect(run.api.settingsCalls == 0)
    #expect(run.reportNowCalls.value == 0)
}

@Test func sendNowDoesNotWakeTheRunningEngine() async {
    let run = await setup(reports: 1)
    let task = Task { await run.engine.run() }
    let connected = await eventually { run.api.pings.count == 1 }
    await run.store.append(makeReport(500))

    _ = await run.engine.sendNow()
    try? await Task.sleep(for: .milliseconds(150))  // the only real wait: a wrongly woken engine would ping at once

    task.cancel()
    #expect(connected)
    #expect(run.api.pings.count == 1)
    #expect(run.api.batches.map(\.count) == [1, 1])
}

// MARK: - Nothing to do

@Test func whenNothingWaitsSendNowDoesNothingAndKeepsTheWindowFree() async {
    let run = await setup()

    let first = await run.engine.sendNow()
    await run.store.append(makeReport(1))
    let second = await run.engine.sendNow()

    #expect(first == .nothingWaiting)
    #expect(second == .tried(waiting: 0))
    #expect(run.api.batches.map(\.count) == [1])
}

@Test func aFailedTryIsReportedAndKeepsTheReports() async {
    let run = await setup(reports: 2)
    run.api.fail(with: .unreachable)

    let result = await run.engine.sendNow()

    #expect(result == .failed(.unreachable))
    #expect(await run.engine.currentState.status == .failing(.unreachable))
    #expect(await run.store.counts().unsent == 2)
}

@Test func aFailedTryAlsoUsesUpTheWindow() async {
    let run = await setup(reports: 2)
    run.api.fail(with: .unreachable)

    _ = await run.engine.sendNow()
    run.api.fail(with: nil)
    let second = await run.engine.sendNow()

    #expect(second == .tooSoon(retryInSeconds: 30))
    #expect(await run.store.counts().unsent == 2)
}

// MARK: - Once in 30 seconds

@Test func aSecondCallInsideThirtySecondsDoesNothingAndSaysSo() async {
    let run = await setup(reports: 2)
    _ = await run.engine.sendNow()
    await run.store.append(makeReport(100))
    run.clock.advance(10)

    let second = await run.engine.sendNow()

    #expect(second == .tooSoon(retryInSeconds: 20))
    #expect(run.api.batches.map(\.count) == [2])
    #expect(await run.store.counts().unsent == 1)
}

@Test func justBeforeThirtySecondsItIsStillTooSoon() async {
    let run = await setup(reports: 1)
    _ = await run.engine.sendNow()
    await run.store.append(makeReport(100))
    run.clock.advance(29.5)

    #expect(await run.engine.sendNow() == .tooSoon(retryInSeconds: 1))
}

@Test func afterThirtySecondsItWorksAgain() async {
    let run = await setup(reports: 1)
    _ = await run.engine.sendNow()
    await run.store.append(makeReport(100))
    run.clock.advance(30)

    let again = await run.engine.sendNow()

    #expect(again == .tried(waiting: 0))
    #expect(run.api.batches.map(\.count) == [1, 1])
}

@Test func aClockThatWentBackDoesNotBlockSendNow() async {
    let run = await setup(reports: 1)
    _ = await run.engine.sendNow()
    await run.store.append(makeReport(100))
    run.clock.advance(-3600)

    #expect(await run.engine.sendNow() == .tried(waiting: 0))
}

// MARK: - A send already running

@Test func whileASendRunsAnotherSendNowDoesNothingAndSaysSo() async {
    let api = BlockingAPI()
    let store = makeStore()
    await store.append(makeReport(1))
    let clock = FakeClock()
    let engine = SyncEngine(
        api: api, store: store, monitor: FakeNetwork(), settings: SettingsBox(), deviceID: deviceID,
        reportNow: {}, now: { clock.now }
    )
    let first = Task { await engine.sendNow() }
    let started = await eventually { api.sendCalls.value == 1 }

    let second = await engine.sendNow()
    api.release()
    let firstResult = await first.value

    #expect(started)
    #expect(second == .alreadySending)
    #expect(firstResult == .tried(waiting: 0))
    #expect(api.sendCalls.value == 1)
}

@Test func aNormalRoundDuringASendNowDoesNotSendTheSameReportsTwice() async {
    let api = BlockingAPI()
    let store = makeStore()
    await store.append(makeReport(1))
    let engine = SyncEngine(
        api: api, store: store, monitor: FakeNetwork(), settings: SettingsBox(), deviceID: deviceID,
        reportNow: {}, now: { testNow }
    )
    let first = Task { await engine.sendNow() }
    let started = await eventually { api.sendCalls.value == 1 }

    _ = await engine.step()
    api.release()
    _ = await first.value

    #expect(started)
    #expect(api.sendCalls.value == 1)
    #expect(await store.counts() == BufferCounts(unsent: 0, sent: 1))
}

// MARK: - The number the window shows, and the service

@Test func theStateTellsHowManyReportsWait() {
    var state = SyncState()
    #expect(state.waitingReports == 0)

    state.counts = BufferCounts(unsent: 4, sent: 9, rejected: 1, lostUnsent: 2)

    #expect(state.waitingReports == 4)
}

@MainActor
@Test func theServiceThatIsNotRunningDoesNotSend() async {
    let service = ReportingService(files: ClientFiles(directory: temporaryDirectory()), onChange: { _ in })

    #expect(await service.sendNow() == .notRunning)
}
