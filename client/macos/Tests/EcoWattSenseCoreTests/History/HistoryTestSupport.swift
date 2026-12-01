import Foundation
@testable import EcoWattSenseCore

// Helpers shared by the history tests: a UTC time from text, and a sample with only the values a test needs.

/// A time from the history text form `yyyy-MM-ddTHH:mm:ssZ`. The text must be valid.
func historyTime(_ text: String) -> Date {
    HistoryTime.parseStamp(text) ?? Date(timeIntervalSince1970: 0)
}

/// The time `text` plus `seconds` (also fractions of a second).
func historyTime(_ text: String, plus seconds: TimeInterval) -> Date {
    historyTime(text).addingTimeInterval(seconds)
}

/// A sample at `text` with the whole-Mac power given and everything else at a quiet default.
func historySample(
    _ text: String, device: Double? = nil, chip: Double? = nil, battery: Double? = nil,
    onBattery: Bool = false, state: ActivityState? = .active, idle: Double? = 0, cpu: Double? = nil
) -> Sample {
    Sample(
        time: historyTime(text), deviceWatts: device, chipWatts: chip, batteryWatts: battery,
        onBattery: onBattery, state: state, idleSeconds: idle, cpuPercent: cpu)
}

typealias Sample = HistorySample

/// A header line and rows made into the text of a history file, with a line break after each line.
func historyFileText(_ lines: [String]) -> String {
    lines.joined(separator: "\n") + "\n"
}

/// A history row line in the form the Windows reader test uses (Test-HistoryReader.ps1, function Row).
func windowsStyleRow(_ stamp: String, battery: String = "0", state: String = "2", device: String = "4.5") -> String {
    "v1,\(stamp),60,\(battery),\(state),10,5.0,\(device),2.0,0.000,L2"
}

/// Writes a history file `<folder>/<day>.csv` and returns nothing; the folder is made when missing.
func writeHistoryFile(_ folder: URL, _ day: String, _ lines: [String]) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("\(day).csv")
    try historyFileText(lines).write(to: file, atomically: true, encoding: .utf8)
}
