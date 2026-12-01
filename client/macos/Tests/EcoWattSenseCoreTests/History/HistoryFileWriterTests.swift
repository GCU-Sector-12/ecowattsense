import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of the history files: one file per UTC day, the header once, old files deleted at the change of day.
// Every test uses its own temporary folder. Nothing here touches the real data folder of the app.

private let header = HistoryRowFormat.header

private func row(_ end: String, device: Double = 4.5) -> HistoryRow {
    HistoryRow(endUTC: historyTime(end), seconds: 60, onBattery: false, state: .active, idleSeconds: 3, cpuPercent: 5,
               deviceW: device, measuredW: device, batteryW: 0, level: "L1")
}

private func fileText(_ folder: URL, _ day: String) -> String? {
    try? String(contentsOf: folder.appendingPathComponent("\(day).csv"), encoding: .utf8)
}

private func names(_ folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
}

@Test func theHistoryFolderIsInsideTheFilesFolder() {
    let files = ClientFiles(directory: temporaryDirectory())

    #expect(files.historyDirectory == files.directory.appendingPathComponent("history", isDirectory: true))
}

@Test func theFileNameIsTheUTCDate() {
    #expect(HistoryFileWriter.fileName(for: historyTime("2026-11-14T23:59:59Z")) == "2026-11-14.csv")
    #expect(HistoryFileWriter.fileName(for: historyTime("2026-11-15T00:00:00Z")) == "2026-11-15.csv")
}

@Test func theFirstRowMakesTheFolderAndTheFileWithTheHeader() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    var writer = HistoryFileWriter(directory: folder)

    try writer.append(row("2026-11-14T10:05:00Z"))

    let expected = header + "\n" + HistoryRowFormat.line(for: row("2026-11-14T10:05:00Z")) + "\n"
    #expect(fileText(folder, "2026-11-14") == expected)
}

@Test func theNextRowsAreAppendedWithoutAnotherHeader() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    var writer = HistoryFileWriter(directory: folder)

    try writer.append(row("2026-11-14T10:05:00Z"))
    try writer.append(row("2026-11-14T10:06:00Z"))

    let text = try #require(fileText(folder, "2026-11-14"))
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    #expect(lines.count == 4)
    #expect(lines.filter { $0.hasPrefix("v1,ts_utc") }.count == 1)
    #expect(text.hasSuffix("\n"))
}

@Test func eachUTCDayGetsItsOwnFile() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    var writer = HistoryFileWriter(directory: folder)

    try writer.append(row("2026-11-14T23:59:00Z"))
    try writer.append(row("2026-11-15T00:00:00Z"))
    try writer.append(row("2026-11-15T00:01:00Z"))

    #expect(names(folder) == ["2026-11-14.csv", "2026-11-15.csv"])
    #expect(fileText(folder, "2026-11-15")?.hasPrefix(header + "\n") == true)
}

@Test func filesOlderThanTwoDaysAreDeletedAtTheChangeOfDayAndNothingElse() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    let others = ["notes.txt", "2026-13-40.csv", "2026-11-01.csv.bak", "x2026-11-01.csv"]
    try ["2026-11-09", "2026-11-10", "2026-11-11", "2026-11-12", "2026-11-13"].forEach { try writeHistoryFile(folder, $0, [header]) }
    try others.forEach { try Data("keep".utf8).write(to: folder.appendingPathComponent($0)) }
    var writer = HistoryFileWriter(directory: folder)

    try writer.append(row("2026-11-14T10:05:00Z"))

    // Today is the 14th: the 12th, 13th and 14th stay; the 11th and older go.
    let expected = ["2026-11-12.csv", "2026-11-13.csv", "2026-11-14.csv"] + others
    #expect(names(folder) == expected.sorted())
}

@Test func theDeleteRunsOnceADayNotWithEveryRow() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    var writer = HistoryFileWriter(directory: folder)
    try writer.append(row("2026-11-14T10:05:00Z"))
    try writeHistoryFile(folder, "2026-11-01", [header])

    try writer.append(row("2026-11-14T10:06:00Z"))
    #expect(names(folder).contains("2026-11-01.csv"))

    try writer.append(row("2026-11-15T00:00:00Z"))
    #expect(names(folder).contains("2026-11-01.csv") == false)
}

@Test func deleteOldFilesGivesTheNumberDeletedAndZeroForAMissingFolder() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    #expect(HistoryFileWriter.deleteOldFiles(in: folder, now: historyTime("2026-11-14T10:00:00Z")) == 0)

    try writeHistoryFile(folder, "2026-11-10", [header])
    try writeHistoryFile(folder, "2026-11-11", [header])
    try writeHistoryFile(folder, "2026-11-12", [header])

    #expect(HistoryFileWriter.deleteOldFiles(in: folder, now: historyTime("2026-11-14T10:00:00Z")) == 2)
}

@Test func aLinkWithAHistoryNameIsNotDeleted() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    let target = temporaryDirectory().appendingPathComponent("precious.txt")
    try Data("precious".utf8).write(to: target)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("2026-11-01.csv"), withDestinationURL: target)

    let deleted = HistoryFileWriter.deleteOldFiles(in: folder, now: historyTime("2026-11-14T10:00:00Z"))

    #expect(deleted == 0)
    #expect(FileManager.default.fileExists(atPath: target.path))
}

@Test func aFolderThatCannotBeMadeGivesAnErrorNotACrash() throws {
    let base = temporaryDirectory()
    let blocker = base.appendingPathComponent("history")
    try Data("a file, not a folder".utf8).write(to: blocker)
    var writer = HistoryFileWriter(directory: blocker)

    #expect(throws: HistoryFileError.folderUnavailable) { try writer.append(row("2026-11-14T10:05:00Z")) }
}

@Test func aFolderThatIsNotWritableGivesAnError() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
    var writer = HistoryFileWriter(directory: folder)

    #expect(throws: HistoryFileError.openFailed) { try writer.append(row("2026-11-14T10:05:00Z")) }
}

@Test func aFailedWriteGivesAnErrorAndAShortWriteToo() throws {
    let file = temporaryDirectory().appendingPathComponent("2026-11-14.csv")

    #expect(throws: HistoryFileError.writeFailed) { try HistoryFileWriter.appendLine("v1,x", header: header, toFile: file.path, write: { _, _ in -1 }) }
    #expect(throws: HistoryFileError.writeFailed) { try HistoryFileWriter.appendLine("v1,x", header: header, toFile: file.path, write: { _, _ in 3 }) }
}

@Test func aHalfWrittenRowIsEndedBeforeTheNextRowSoTheNextRowStaysWhole() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let partial = header + "\n" + "v1,2026-11-14T10:04:00Z,60,0,2,3,5.0,4.5"
    try Data(partial.utf8).write(to: folder.appendingPathComponent("2026-11-14.csv"))
    var writer = HistoryFileWriter(directory: folder)

    try writer.append(row("2026-11-14T10:05:00Z"))

    let result = HistoryReader.read(directory: folder, now: historyTime("2026-11-14T10:10:00Z"))
    #expect(result.rows.count == 1)
    #expect(result.badRows == 1)
}

@Test func anEmptyFileGetsTheHeaderBeforeTheFirstRow() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appendingPathComponent("2026-11-14.csv"))
    var writer = HistoryFileWriter(directory: folder)

    try writer.append(row("2026-11-14T10:05:00Z"))

    #expect(fileText(folder, "2026-11-14")?.hasPrefix(header + "\n") == true)
}

@Test func aLinkInPlaceOfTodaysFileIsNotFollowed() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    let target = temporaryDirectory().appendingPathComponent("precious.txt")
    try Data("precious".utf8).write(to: target)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("2026-11-14.csv"), withDestinationURL: target)
    var writer = HistoryFileWriter(directory: folder)

    #expect(throws: HistoryFileError.openFailed) { try writer.append(row("2026-11-14T10:05:00Z")) }
    #expect(try String(contentsOf: target, encoding: .utf8) == "precious")
}

@Test func aRowTheReaderWouldRefuseIsNotWritten() throws {
    let folder = temporaryDirectory().appendingPathComponent("history", isDirectory: true)
    var writer = HistoryFileWriter(directory: folder)
    let bad = HistoryRow(endUTC: historyTime("2026-11-14T10:05:00Z"), seconds: 0, onBattery: false)

    #expect(throws: HistoryFileError.invalidRow) { try writer.append(bad) }
    #expect(FileManager.default.fileExists(atPath: folder.path) == false)
}
