import Foundation

public enum ReportStatus: String, Codable, Equatable, Sendable {
    case unsent
    case sent
    /// The server said the report is wrong. Sending it again would not help.
    case rejected
}

public struct StoredReport: Codable, Equatable, Sendable {
    public let id: Int
    public let report: Report
    public var status: ReportStatus
}

public struct BufferCounts: Equatable, Sendable {
    public var unsent = 0
    public var sent = 0
    public var rejected = 0
    /// Reports that were never sent and were pushed out because the buffer was full or too old.
    public var lostUnsent = 0

    public init(unsent: Int = 0, sent: Int = 0, rejected: Int = 0, lostUnsent: Int = 0) {
        self.unsent = unsent
        self.sent = sent
        self.rejected = rejected
        self.lostUnsent = lostUnsent
    }
}

/// Where reports wait until the server has them.
public protocol ReportStore: Sendable {
    func append(_ report: Report) async
    /// Oldest first.
    func unsent(limit: Int) async -> [StoredReport]
    func mark(_ ids: [Int], as status: ReportStatus) async
    func counts() async -> BufferCounts
    /// Empties the buffer. Returns how many reports had not been sent.
    @discardableResult func clear() async -> Int
}

/// A circular buffer in a file: the last 7 days. When it is full or a report is older, the oldest
/// go first, also when they were not sent (they are counted in `lostUnsent`).
public actor FileReportStore: ReportStore {
    public static let defaultWindow: TimeInterval = 7 * 24 * 3600
    /// A guard for very short test intervals. At the normal 5 minutes a week is about 2000 reports.
    public static let defaultMaxReports = 20_000

    private struct Contents: Codable {
        var nextID = 1
        var lostUnsent = 0
        var reports: [StoredReport] = []

        enum CodingKeys: String, CodingKey {
            case nextID = "next_id"
            case lostUnsent = "lost_unsent"
            case reports
        }
    }

    private let file: URL
    private let window: TimeInterval
    private let maxReports: Int
    private let now: @Sendable () -> Date
    private var contents: Contents

    public init(
        file: URL,
        window: TimeInterval = FileReportStore.defaultWindow,
        maxReports: Int = FileReportStore.defaultMaxReports,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.file = file
        self.window = window
        self.maxReports = maxReports
        self.now = now
        contents = Self.load(file)
    }

    public func append(_ report: Report) {
        let known = contents.reports.contains { $0.report.timestamp == report.timestamp }
        guard !known else { return }
        contents.reports.append(StoredReport(id: contents.nextID, report: report, status: .unsent))
        contents.nextID += 1
        prune()
        save()
    }

    public func unsent(limit: Int) -> [StoredReport] {
        let waiting = contents.reports.filter { $0.status == .unsent }
        return Array(waiting.sorted { $0.report.timestamp < $1.report.timestamp }.prefix(limit))
    }

    public func mark(_ ids: [Int], as status: ReportStatus) {
        let wanted = Set(ids)
        for index in contents.reports.indices where wanted.contains(contents.reports[index].id) {
            contents.reports[index].status = status
        }
        save()
    }

    public func counts() -> BufferCounts {
        BufferCounts(
            unsent: howMany(.unsent),
            sent: howMany(.sent),
            rejected: howMany(.rejected),
            lostUnsent: contents.lostUnsent
        )
    }

    private func howMany(_ status: ReportStatus) -> Int {
        contents.reports.filter { $0.status == status }.count
    }

    @discardableResult public func clear() -> Int {
        let waiting = contents.reports.filter { $0.status == .unsent }.count
        contents.reports = []
        save()
        return waiting
    }

    /// The oldest go first: by age, then by count.
    private func prune() {
        let oldest = now().addingTimeInterval(-window)
        let kept = contents.reports.filter { $0.report.timestamp >= oldest }
        let newest = Array(kept.suffix(maxReports))
        let keptIDs = Set(newest.map(\.id))
        let dropped = contents.reports.filter { !keptIDs.contains($0.id) }
        contents.lostUnsent += dropped.filter { $0.status == .unsent }.count
        contents.reports = newest
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? Wire.encoder().encode(contents) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// A file we cannot read is set aside, not deleted, and we start with an empty buffer.
    private static func load(_ file: URL) -> Contents {
        guard let data = try? Data(contentsOf: file) else { return Contents() }
        if let contents = try? Wire.decoder().decode(Contents.self, from: data) { return contents }
        let aside = file.deletingPathExtension().appendingPathExtension("unreadable.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: file, to: aside)
        return Contents()
    }
}
