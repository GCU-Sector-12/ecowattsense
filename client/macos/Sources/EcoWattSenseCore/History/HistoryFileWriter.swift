// HistoryFileWriter.swift: the daily history files `<files folder>/history/<yyyy-MM-dd>.csv` (UTC date).
// Who uses it: the part of the app that gets rows from HistoryMinuteBuilder appends each one here.
// Same file form as the Windows service (history_file.cpp): the header goes into a new or empty file in the same
// write as the first row, rows are appended, and files older than 2 days are deleted at the change of day.
import Foundation

/// A call like `write(2)`: descriptor and bytes; gives the number of bytes written or -1. A test can give a
/// failing one.
typealias HistoryWriteCall = @Sendable (Int32, [UInt8]) -> Int

/// Why a row could not be written. Fixed words only: no path and no text of the row is kept in an error.
public enum HistoryFileError: Error, Equatable, Sendable {
    /// The `history` folder cannot be made or is not a folder.
    case folderUnavailable
    /// The file of the day cannot be opened (no right to write, a link in its place, no free space for a new file).
    case openFailed
    /// The write failed or wrote less than the whole line.
    case writeFailed
    /// The row is not one the reader would take (for example seconds outside 1 to 86400).
    case invalidRow
}

public extension ClientFiles {
    /// The folder of the history files, `history` inside the files folder.
    var historyDirectory: URL {
        directory.appendingPathComponent("history", isDirectory: true)
    }
}

/// Appends rows to the files of the days and cleans old files. The owner keeps one writer.
public struct HistoryFileWriter: Sendable {
    /// Files of the days before today minus this many days are deleted (today and the 2 days before stay).
    public static let keepDays = 2
    /// The history folder.
    public let directory: URL
    private var lastDay: Int?

    /// Makes a writer for a history folder (use `ClientFiles.historyDirectory`). Nothing is touched yet.
    public init(directory: URL) {
        self.directory = directory
    }

    /// The file name of the UTC day of a time, for example `2026-11-14.csv`.
    public static func fileName(for date: Date) -> String {
        HistoryTime.dayName(date) + ".csv"
    }

    /// Appends one row to the file of the UTC day of the end of the row. At the first row of a run and at the first
    /// row of a new day, files older than 2 days are deleted first.
    /// - Throws: `HistoryFileError` when the row is bad, the folder or the file cannot be used or the write fails.
    ///   A failed write may leave half a line; the next row starts on a new line, and the reader counts the half
    ///   line as one bad row.
    public mutating func append(_ row: HistoryRow) throws {
        let line = HistoryRowFormat.line(for: row)
        guard HistoryRowFormat.parse(line) != nil else { throw HistoryFileError.invalidRow }
        clean(forDayOf: row.endUTC)
        let made: Void? = try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard made != nil else { throw HistoryFileError.folderUnavailable }
        let file = directory.appendingPathComponent(Self.fileName(for: row.endUTC))
        try Self.appendLine(line, header: HistoryRowFormat.header, toFile: file.path)
    }

    /// Deletes the old files when the day of `time` is not the day of the last row.
    private mutating func clean(forDayOf time: Date) {
        let day = HistoryTime.dayNumber(time)
        guard day != lastDay else { return }
        lastDay = day
        Self.deleteOldFiles(in: directory, now: time)
    }

    /// Deletes the files of the folder whose name is exactly a valid date and `.csv`, whose date is more than 2 days
    /// before the UTC date of `now`, and that are plain files. Other names and links are never touched.
    /// - Returns: How many files were deleted. A missing or unreadable folder gives 0.
    @discardableResult
    public static func deleteOldFiles(in directory: URL, now: Date) -> Int {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return 0 }
        let cutoff = HistoryTime.dayNumber(now) - keepDays
        return names.map { deleteIfOld(name: $0, in: directory, before: cutoff) }.reduce(0, +)
    }

    /// Deletes one entry when it is a history file older than the cutoff day. Gives 1 when deleted, else 0.
    private static func deleteIfOld(name: String, in directory: URL, before cutoff: Int) -> Int {
        guard let day = HistoryTime.parseDayFileName(name), day < cutoff else { return 0 }
        let url = directory.appendingPathComponent(name)
        guard isPlainFile(url) else { return 0 }
        return (try? FileManager.default.removeItem(at: url)) == nil ? 0 : 1
    }

    /// True for a regular file; a link, even to a file, is not one.
    private static func isPlainFile(_ url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let type = attributes?[.type] as? FileAttributeType
        return type == .typeRegular
    }

    /// Appends a line, with the header first when the file is new or empty, in one write. The file is opened for
    /// append, so two writers never mix the bytes of a line. A link in place of the file is not followed.
    /// - Parameters:
    ///   - line: The row, without a line break.
    ///   - header: The header line, used only for a new or empty file.
    ///   - path: The file.
    ///   - write: The call that writes the bytes; the real `write` unless a test gives another.
    /// - Throws: `openFailed` or `writeFailed`.
    static func appendLine(
        _ line: String, header: String, toFile path: String, write: HistoryWriteCall = HistoryFileWriter.systemWrite
    ) throws {
        let descriptor = Darwin.open(path, O_RDWR | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw HistoryFileError.openFailed }
        defer { Darwin.close(descriptor) }
        let bytes = Array((startOfWrite(descriptor, header: header) + line + "\n").utf8)
        let written = write(descriptor, bytes)
        guard written == bytes.count else { throw HistoryFileError.writeFailed }
    }

    /// The real `write`.
    static let systemWrite: HistoryWriteCall = { descriptor, bytes in
        bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
    }

    /// What goes before the row: the header line for an empty file, a line break when the file does not end with
    /// one (a half written row of an earlier failure), else nothing.
    private static func startOfWrite(_ descriptor: Int32, header: String) -> String {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { return "" }
        guard info.st_size > 0 else { return header + "\n" }
        var last: UInt8 = 10
        let count = pread(descriptor, &last, 1, info.st_size - 1)
        return count == 1 && last != 10 ? "\n" : ""
    }
}
