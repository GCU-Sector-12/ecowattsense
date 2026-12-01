import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of the 24 hour reader. The cases follow the Windows reader test (Test-HistoryReader.ps1) so one
// file means the same on both sides. Every test uses its own temporary folder.

private let header = HistoryRowFormat.header
private let now = historyTime("2026-11-14T10:00:00Z")

private func folderForTest() -> URL {
    temporaryDirectory().appendingPathComponent("history", isDirectory: true)
}

@Test func aMissingFolderGivesNoRowsAndNoError() {
    let result = HistoryReader.read(directory: folderForTest(), now: now)

    #expect(result.rows.isEmpty)
    #expect(result.badRows == 0)
    #expect(result.filesRead == 0)
    #expect(result.filesUnreadable == 0)
}

@Test func anEmptyFileAndAFileWithOnlyTheHeaderAreReadAndHaveNoRows() throws {
    let folder = folderForTest()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appendingPathComponent("2026-11-14.csv"))
    let empty = HistoryReader.read(directory: folder, now: now)
    try writeHistoryFile(folder, "2026-11-14", [header])
    let headerOnly = HistoryReader.read(directory: folder, now: now)

    #expect(empty.filesRead == 1 && empty.rows.isEmpty && empty.filesUnreadable == 0)
    #expect(headerOnly.filesRead == 1 && headerOnly.rows.isEmpty)
}

@Test func aFileWithAnUnknownFirstLineIsUnreadableAndItsRowsAreNotUsed() throws {
    let folder = folderForTest()
    try writeHistoryFile(folder, "2026-11-14", ["v2,ts_utc", windowsStyleRow("2026-11-14T09:00:00Z")])

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.filesUnreadable == 1)
    #expect(result.filesRead == 0)
    #expect(result.rows.isEmpty)
}

@Test func badRowsAreSkippedAndCounted() throws {
    // The same lines as the Windows test: seven bad rows, one empty line (not counted) and two good rows.
    let folder = folderForTest()
    try writeHistoryFile(folder, "2026-11-14", [
        header,
        windowsStyleRow("2026-11-14T09:00:00Z"),
        "v1,2026-11-14T09:01:00Z,60,0",
        windowsStyleRow("yesterday"),
        windowsStyleRow("2026-11-14T09:02:00Z", battery: "0", state: "2", device: "99999"),
        windowsStyleRow("2026-11-14T09:03:00Z", battery: "0", state: "7"),
        windowsStyleRow("2026-11-14T09:04:00Z", battery: "2"),
        windowsStyleRow("2026-11-14T09:05:00Z", battery: "0", state: "2", device: "NaN"),
        "v1,2026-11-14T09:06:00Z,60,0,2,10,5.0,4.5,2.0,0.000,LX",
        "",
        windowsStyleRow("2026-11-14T09:07:00Z"),
    ])

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.rows.count == 2)
    #expect(result.badRows == 7)
}

@Test func emptyFieldsAreUnknownAndAGapIsJustMissingRows() throws {
    let folder = folderForTest()
    try writeHistoryFile(folder, "2026-11-14", [
        header, "v1,2026-11-14T09:00:00Z,60,1,,,,,,,", windowsStyleRow("2026-11-14T09:05:00Z"),
    ])

    let result = HistoryReader.read(directory: folder, now: now)

    let first = try #require(result.rows.first)
    let last = try #require(result.rows.last)
    #expect(result.rows.count == 2)
    #expect(result.badRows == 0)
    #expect(first.onBattery && first.state == nil && first.deviceW == nil)
    #expect(last.deviceW == 4.5 && last.level == "L2" && last.state == .active)
}

@Test func aLastLineWithoutALineBreakMayBeHalfWrittenAndIsDroppedNotCounted() throws {
    let folder = folderForTest()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let text = header + "\n" + windowsStyleRow("2026-11-14T09:00:00Z") + "\n" + "v1,2026-11-14T09:01:00Z,60,0,2,10,5.0,4"
    try Data(text.utf8).write(to: folder.appendingPathComponent("2026-11-14.csv"))

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.rows.count == 1)
    #expect(result.badRows == 0)
}

@Test func twoFilesAcrossMidnightGiveTheRowsOfTheLast24HoursOldestFirst() throws {
    let folder = folderForTest()
    try writeHistoryFile(folder, "2026-11-13", [
        header,
        windowsStyleRow("2026-11-13T09:59:00Z"),
        windowsStyleRow("2026-11-13T10:01:00Z"),
        windowsStyleRow("2026-11-13T23:59:00Z"),
    ])
    try writeHistoryFile(folder, "2026-11-14", [
        header, windowsStyleRow("2026-11-14T09:59:00Z"), windowsStyleRow("2026-11-14T00:01:00Z"),
    ])

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.filesRead == 2)
    let first = try #require(result.rows.first)
    let last = try #require(result.rows.last)
    #expect(result.rows.count == 4)
    #expect(first.endUTC == historyTime("2026-11-13T10:01:00Z"))
    #expect(last.endUTC == historyTime("2026-11-14T09:59:00Z"))
    #expect(result.rows.map(\.endUTC) == result.rows.map(\.endUTC).sorted())
}

@Test func aFileOfAnotherDayIsNotRead() throws {
    let folder = folderForTest()
    try writeHistoryFile(folder, "2026-11-12", [header, windowsStyleRow("2026-11-14T09:00:00Z")])

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.rows.isEmpty)
    #expect(result.filesRead == 0)
}

@Test func aFileWithWindowsLineEndingsIsRead() throws {
    let folder = folderForTest()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let text = header + "\r\n" + windowsStyleRow("2026-11-14T09:00:00Z") + "\r\n"
    try Data(text.utf8).write(to: folder.appendingPathComponent("2026-11-14.csv"))

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.rows.count == 1)
    #expect(result.badRows == 0)
    #expect(result.filesUnreadable == 0)
}

@Test func aFileThatIsTooBigOrNotTextIsUnreadable() throws {
    let folder = folderForTest()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let big = Data(repeating: UInt8(ascii: "x"), count: HistoryReader.maxFileBytes + 1)
    try big.write(to: folder.appendingPathComponent("2026-11-13.csv"))
    try Data([0xFF, 0xFE, 0x0A]).write(to: folder.appendingPathComponent("2026-11-14.csv"))

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.filesUnreadable == 2)
    #expect(result.rows.isEmpty)
}

@Test func aFolderInPlaceOfAFileIsUnreadableNotACrash() throws {
    let folder = folderForTest()
    try FileManager.default.createDirectory(
        at: folder.appendingPathComponent("2026-11-14.csv", isDirectory: true), withIntermediateDirectories: true)

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(result.filesUnreadable == 1)
    #expect(result.rows.isEmpty)
}

@Test func theReaderReadsWhatTheWriterWrote() throws {
    let folder = folderForTest()
    var writer = HistoryFileWriter(directory: folder)
    var builder = HistoryMinuteBuilder()
    var written: [HistoryRow] = []
    for second in stride(from: 0, through: 180, by: 20) {
        let sample = Sample(time: historyTime("2026-11-14T09:30:00Z", plus: Double(second)), deviceWatts: 7, state: .idle, idleSeconds: 200)
        written += builder.add(sample)
    }
    try written.forEach { try writer.append($0) }

    let result = HistoryReader.read(directory: folder, now: now)

    #expect(written.count == 3)
    #expect(result.rows.count == 3)
    #expect(result.badRows == 0)
    #expect(result.rows.map(\.deviceW) == [7.0, 7.0, 7.0])
}
