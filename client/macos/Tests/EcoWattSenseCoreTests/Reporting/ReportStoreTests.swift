import Foundation
import Testing
@testable import EcoWattSenseCore

@Test func reportsWaitInTheOrderOfTheirTimes() async {
    let store = makeStore()
    await store.append(makeReport(20))
    await store.append(makeReport(10))
    await store.append(makeReport(30))

    let waiting = await store.unsent(limit: 10)

    #expect(waiting.map(\.report.timestamp) == [makeReport(10), makeReport(20), makeReport(30)].map(\.timestamp))
}

@Test func unsentGivesAtMostTheLimit() async {
    let store = makeStore()
    for second in 0..<5 { await store.append(makeReport(second)) }

    #expect(await store.unsent(limit: 2).count == 2)
}

@Test func aSentReportDoesNotWaitAnyMore() async {
    let store = makeStore()
    await store.append(makeReport(1))
    await store.append(makeReport(2))
    let first = await store.unsent(limit: 1)

    await store.mark(first.map(\.id), as: .sent)

    #expect(await store.unsent(limit: 10).count == 1)
    #expect(await store.counts() == BufferCounts(unsent: 1, sent: 1))
}

@Test func aRejectedReportIsKeptButNotSentAgain() async {
    let store = makeStore()
    await store.append(makeReport(1))
    let waiting = await store.unsent(limit: 1)

    await store.mark(waiting.map(\.id), as: .rejected)

    #expect(await store.unsent(limit: 10).isEmpty)
    #expect(await store.counts().rejected == 1)
}

@Test func theSameMomentIsStoredOnce() async {
    let store = makeStore()
    await store.append(makeReport(5))
    await store.append(makeReport(5))

    #expect(await store.counts().unsent == 1)
}

@Test func reportsSurviveARestart() async {
    let file = temporaryDirectory().appendingPathComponent("reports.json")
    let first = makeStore(file: file)
    await first.append(makeReport(1))
    await first.append(makeReport(2))
    await first.mark(await first.unsent(limit: 1).map(\.id), as: .sent)

    let second = makeStore(file: file)

    #expect(await second.counts() == BufferCounts(unsent: 1, sent: 1))
    #expect(await second.unsent(limit: 10).first?.report == makeReport(2))
}

@Test func reportsOlderThanTheWindowGoFirst() async {
    let store = makeStore(window: 100)
    await store.append(makeReport(-500))  // older than 100 s before "now"
    await store.append(makeReport(-50))
    await store.append(makeReport(10))

    #expect(await store.counts().unsent == 2)
    #expect(await store.unsent(limit: 10).first?.report == makeReport(-50))
}

@Test func theWindowIsSevenDays() {
    #expect(FileReportStore.defaultWindow == 7 * 24 * 3600)
}

@Test func whenTheBufferIsFullTheOldestGoFirstAndAreCounted() async {
    let store = makeStore(maxReports: 3)
    for second in 1...5 { await store.append(makeReport(second)) }

    let counts = await store.counts()

    #expect(counts.unsent == 3)
    #expect(counts.lostUnsent == 2)
    #expect(await store.unsent(limit: 10).first?.report == makeReport(3))
}

@Test func aSentReportThatIsPushedOutIsNotLost() async {
    let store = makeStore(maxReports: 2)
    await store.append(makeReport(1))
    await store.mark(await store.unsent(limit: 1).map(\.id), as: .sent)
    await store.append(makeReport(2))
    await store.append(makeReport(3))

    #expect(await store.counts().lostUnsent == 0)
}

@Test func theLostCountSurvivesARestart() async {
    let file = temporaryDirectory().appendingPathComponent("reports.json")
    let first = makeStore(maxReports: 1, file: file)
    await first.append(makeReport(1))
    await first.append(makeReport(2))

    #expect(await makeStore(maxReports: 1, file: file).counts().lostUnsent == 1)
}

@Test func clearEmptiesTheBufferAndSaysHowManyWereWaiting() async {
    let store = makeStore()
    await store.append(makeReport(1))
    await store.append(makeReport(2))
    await store.mark(await store.unsent(limit: 1).map(\.id), as: .sent)

    let waiting = await store.clear()

    #expect(waiting == 1)
    #expect(await store.counts() == BufferCounts())
}

@Test func aFileThatCannotBeReadIsSetAsideAndTheBufferStartsEmpty() async throws {
    let directory = temporaryDirectory()
    let file = directory.appendingPathComponent("reports.json")
    try Data("not json".utf8).write(to: file)

    let store = makeStore(file: file)
    await store.append(makeReport(1))

    #expect(await store.counts().unsent == 1)
    #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("reports.unreadable.json").path))
}

@Test func theIDsNeverRepeatAfterAClear() async {
    let store = makeStore()
    await store.append(makeReport(1))
    let firstID = await store.unsent(limit: 1).first?.id
    await store.clear()
    await store.append(makeReport(2))

    #expect(await store.unsent(limit: 1).first?.id != firstID)
}
