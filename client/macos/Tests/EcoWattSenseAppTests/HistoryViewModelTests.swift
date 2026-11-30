// HistoryViewModelTests.swift: when the 24 hour views read the history again. A new row while the window is
// visible, and the moment the window is shown. Never while it is hidden. A failed read shows no data, not zero.
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private final class ReadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0
    private var answer = HistoryReadResult()

    var count: Int { lock.withLock { reads } }

    func set(_ result: HistoryReadResult) { lock.withLock { answer = result } }

    func read() -> HistoryReadResult {
        lock.withLock {
            reads += 1
            return answer
        }
    }
}

private func result(rows: [HistoryRow], unreadable: Int = 0) -> HistoryReadResult {
    var value = HistoryReadResult()
    value.rows = rows
    value.filesUnreadable = unreadable
    return value
}

private func oneRow() -> HistoryRow {
    HistoryRow(endUTC: Date().addingTimeInterval(-60), seconds: 60, onBattery: false, state: .active, deviceW: 10, level: "L1")
}

@MainActor
private func makeModel(_ log: ReadLog) -> HistoryViewModel {
    HistoryViewModel(
        directory: URL(fileURLWithPath: "/nonexistent/history"), timeZone: TimeZone(secondsFromGMT: 0)!,
        read: { _, _ in log.read() })
}

@MainActor @Test func aReloadReadsTheFilesAndBuildsTheChartAndTheDonut() async {
    let log = ReadLog()
    log.set(result(rows: [oneRow()]))
    let model = makeModel(log)
    await model.reload()
    #expect(log.count == 1)
    #expect(model.snapshot.rows.count == 1)
    #expect(model.snapshot.chart.segments.count == 1)
    #expect(model.snapshot.donut.hasData)
}

@MainActor @Test func aFailedReadShowsNoDataAndNoZero() async {
    let log = ReadLog()
    log.set(result(rows: [], unreadable: 1))
    let model = makeModel(log)
    await model.reload()
    #expect(model.snapshot.rows.isEmpty)
    #expect(model.snapshot.chart.segments.isEmpty)
    #expect(!model.snapshot.donut.hasData)
}

@MainActor @Test func aNewRowWhileTheWindowIsVisibleReadsAgain() async {
    let log = ReadLog()
    let model = makeModel(log)
    let task = model.rowWritten()
    await task?.value
    #expect(log.count == 1)
}

@MainActor @Test func aNewRowWhileTheWindowIsHiddenReadsNothing() async {
    let log = ReadLog()
    let model = makeModel(log)
    let hide = model.visibilityChanged(false)
    #expect(hide == nil)
    let task = model.rowWritten()
    #expect(task == nil)
    #expect(log.count == 0)
}

@MainActor @Test func showingTheWindowAgainReadsOnce() async {
    let log = ReadLog()
    let model = makeModel(log)
    model.visibilityChanged(false)
    let task = model.visibilityChanged(true)
    await task?.value
    #expect(log.count == 1)
}
