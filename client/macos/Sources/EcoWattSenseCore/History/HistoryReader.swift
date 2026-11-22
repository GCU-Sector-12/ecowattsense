// HistoryReader.swift: reads the history files of the last 24 hours.
// Who uses it: the main window (chart, donut, power now) asks for the rows when the history changes.
// Same rules as the Windows reader (HistoryReader.cs): the files of the UTC day 24 hours ago and of today, rows
// that ended less than 24 hours ago, oldest first, a row it cannot parse is skipped and counted. The files are
// written while we read, and they are not trusted: size, text and every value are checked.
import Foundation

/// What one call of `HistoryReader.read` found.
public struct HistoryReadResult: Equatable, Sendable {
    /// The rows of the last 24 hours, oldest first.
    public var rows: [HistoryRow] = []
    /// Rows that could not be parsed or had a value out of range.
    public var badRows = 0
    /// Files that exist and have the right first line.
    public var filesRead = 0
    /// Files that exist but cannot be read, are too big, are not text, or have another first line.
    public var filesUnreadable = 0

    /// An empty result.
    public init() {}
}

/// Reads and checks the history files.
public enum HistoryReader {
    /// A file bigger than this is not read. One day is about 100 KB, so this is far above any real file.
    static let maxFileBytes = 8_000_000
    private static let dayLength: TimeInterval = 86_400

    /// Reads the rows of the last 24 hours.
    ///
    /// A missing folder or file gives no rows and no error, so "no history yet" and "all rows were bad" can be told
    /// apart by `badRows` and `filesUnreadable`. A summary of an empty result is "unknown", never 0 kWh.
    /// - Parameters:
    ///   - directory: The history folder (`ClientFiles.historyDirectory`).
    ///   - now: The current time.
    /// - Returns: The rows and the counts. Never throws for file problems.
    public static func read(directory: URL, now: Date) -> HistoryReadResult {
        let cutoff = now.addingTimeInterval(-dayLength)
        var result = HistoryReadResult()
        readFile(directory, dayOf: cutoff, cutoff: cutoff, into: &result)
        readFile(directory, dayOf: now, cutoff: cutoff, into: &result)
        result.rows.sort { $0.endUTC < $1.endUTC }
        return result
    }

    /// Reads the file of one UTC day into the result.
    private static func readFile(_ directory: URL, dayOf time: Date, cutoff: Date, into result: inout HistoryReadResult) {
        let url = directory.appendingPathComponent(HistoryFileWriter.fileName(for: time))
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let lines = completeLines(of: url), hasKnownHeader(lines) else {
            result.filesUnreadable += 1
            return
        }
        result.filesRead += 1
        for line in lines.dropFirst() {
            addLine(line, cutoff: cutoff, into: &result)
        }
    }

    /// The lines of a file that end with a line break. The text after the last break is dropped: the writer may be
    /// halfway through it, and a cut number could look like a good one.
    /// - Returns: The lines, or nil when the file is too big, cannot be read or is not UTF-8 text.
    private static func completeLines(of url: URL) -> [String]? {
        guard let data = try? Data(contentsOf: url), data.count <= maxFileBytes else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let parts = text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        return parts.dropLast().map { String(decoding: $0, as: UTF8.self) }
    }

    /// True for a file that is empty or starts with the header of this format.
    private static func hasKnownHeader(_ lines: [String]) -> Bool {
        guard let first = lines.first else { return true }
        return withoutCarriageReturn(first) == HistoryRowFormat.header
    }

    /// Parses one line and adds the row, counts it as bad, or drops it when it ended before the cutoff.
    /// An empty line is nothing, it is not counted.
    private static func addLine(_ line: String, cutoff: Date, into result: inout HistoryReadResult) {
        let text = withoutCarriageReturn(line)
        guard !text.allSatisfy(\.isWhitespace) else { return }
        guard let row = HistoryRowFormat.parse(text) else {
            result.badRows += 1
            return
        }
        guard row.endUTC >= cutoff else { return }
        result.rows.append(row)
    }

    /// The text without the carriage return that a Windows line break leaves at the end.
    private static func withoutCarriageReturn(_ text: String) -> String {
        text.hasSuffix("\r") ? String(text.dropLast()) : text
    }
}
