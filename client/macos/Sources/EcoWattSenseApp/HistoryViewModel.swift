// HistoryViewModel.swift: reads the history files and keeps what the 24 hour views show: the rows, the chart
// layout and the donut layout. The files are read off the main thread. The views are rebuilt when a new row was
// written and only while the window is visible, and once when the window is shown again. No timer.
// Who uses it: ThisComputerPage (shows `snapshot`), AppDelegate (calls `rowWritten`), the window registry
// (through `LivePowerModel`'s visibility) calls `visibilityChanged`.
import EcoWattSenseCore
import Foundation

/// What the 24 hour views show, made from one read.
struct HistorySnapshot: Equatable {
    /// The rows of the last 24 hours, oldest first. Empty when there is no history or it could not be read.
    var rows: [HistoryRow] = []
    /// The time of the read. It is the right edge of the chart.
    var now = Date(timeIntervalSince1970: 0)
    var chart = HistoryChartLayout()
    var donut = DonutLayout(hasData: false, totalKwh: 0, slices: [])
}

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published private(set) var snapshot = HistorySnapshot()

    private let directory: URL
    private let timeZone: TimeZone
    private let read: @Sendable (URL, Date) async -> HistoryReadResult
    private var isVisible = true
    private var isReading = false
    private var readAgain = false

    /// - Parameters:
    ///   - directory: The history folder.
    ///   - timeZone: The zone of the hour labels.
    ///   - read: Reads the folder. The real one runs `HistoryReader.read` off the main thread.
    init(
        directory: URL,
        timeZone: TimeZone = .current,
        read: @escaping @Sendable (URL, Date) async -> HistoryReadResult = HistoryViewModel.readOffMain
    ) {
        self.directory = directory
        self.timeZone = timeZone
        self.read = read
    }

    /// The real reader. A file that cannot be read gives no rows, which the cards show as unknown.
    static let readOffMain: @Sendable (URL, Date) async -> HistoryReadResult = { directory, now in
        await Task.detached { HistoryReader.read(directory: directory, now: now) }.value
    }

    /// Reads the files and publishes the new picture. A call while a read runs asks for one more read after it.
    func reload() async {
        guard !isReading else {
            readAgain = true
            return
        }
        isReading = true
        repeat {
            readAgain = false
            await readOnce()
        } while readAgain
        isReading = false
    }

    /// A new row was written. Reads again, but only while the window is visible.
    @discardableResult
    func rowWritten() -> Task<Void, Never>? {
        guard isVisible else { return nil }
        return Task { await reload() }
    }

    /// The window was shown or hidden. Showing it reads once, so it is not out of date.
    @discardableResult
    func visibilityChanged(_ visible: Bool) -> Task<Void, Never>? {
        isVisible = visible
        guard visible else { return nil }
        return Task { await reload() }
    }

    private func readOnce() async {
        let now = Date()
        let result = await read(directory, now)
        let rows = result.rows
        snapshot = HistorySnapshot(
            rows: rows, now: now,
            chart: HistoryChartGeometry.build(rows: rows, now: now, timeZone: timeZone),
            donut: DonutGeometry.build(rows: rows, now: now))
    }
}
