// HistoryRowFormat.swift: the text form of one history row, one to one with the Windows energy suite.
// The writer side copies `FormatHistoryRow` (client/spike/energy-suite/native/ews-core/src/history_format.cpp lines 14
// to 55, number text from `FormatFixed` in json_text.cpp line 119, time text from `FormatUtcTime` line 145); the reader
// side copies `HistoryReader.ParseRow` (client/windows/EcoWattSense.Client.Gui/History/HistoryReader.cs lines 74 to 91),
// so a file made by one client is read by the other.
// Who uses it: HistoryFileWriter (line) and HistoryReader (parse).
import Foundation

/// Makes and reads the lines of the history files.
public enum HistoryRowFormat {
    /// The first line of every history file (Windows `kHistoryHeader`, history_format.h line 15).
    public static let header = "v1,ts_utc,seconds,on_battery,state,idle_s,cpu_pct,device_w,measured_w,battery_w,level"

    /// The longest line the reader takes. A real row is about 80 bytes; a longer line is not from us.
    static let maxLineBytes = 256
    private static let fieldCount = 11
    private static let maxSeconds = 86_400
    private static let maxIdleSeconds = 31_536_000.0
    private static let maxWatts = 10_000.0

    /// One field read from a line. `isValid` is false for text that is not allowed, `value` is nil for an empty field.
    private struct Field<Value> {
        let value: Value?
        let isValid: Bool

        static var empty: Field { Field(value: nil, isValid: true) }
        static var bad: Field { Field(value: nil, isValid: false) }
        static func some(_ value: Value) -> Field { Field(value: value, isValid: true) }
    }

    // MARK: - Writing

    /// Makes the line of one row, without a line break:
    /// `v1,<time>,<seconds>,<0|1>,<state>,<idle>,<cpu>,<device_w>,<measured_w>,<battery_w>,<level>`.
    ///
    /// A value that is unknown, not finite or outside the range the reader accepts is an empty field, so every
    /// line written here is a line the reader takes. Numbers have a dot and no locale: the processor load has
    /// one decimal and the powers three.
    public static func line(for row: HistoryRow) -> String {
        let fields = [
            "v1", HistoryTime.stamp(row.endUTC), String(row.seconds), row.onBattery ? "1" : "0",
            stateText(row.state), idleText(row.idleSeconds), decimal(row.cpuPercent, 1, 0, 100),
            decimal(row.deviceW, 3, 0, maxWatts), decimal(row.measuredW, 3, 0, maxWatts),
            decimal(row.batteryW, 3, -maxWatts, maxWatts), levelText(row.level),
        ]
        return fields.joined(separator: ",")
    }

    /// The state as its number (2 active, 1 idle, 0 unused), or an empty text.
    private static func stateText(_ state: ActivityState?) -> String {
        guard let state else { return "" }
        return String(state.rawValue)
    }

    /// The idle seconds as a whole number, or an empty text when unknown or out of range.
    private static func idleText(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds <= maxIdleSeconds else { return "" }
        return String(Int(seconds.rounded(.down)))
    }

    /// A number with fixed decimals, or an empty text when unknown, not finite or outside `low` to `high`.
    private static func decimal(_ value: Double?, _ places: Int, _ low: Double, _ high: Double) -> String {
        guard let value, value.isFinite, value >= low, value <= high else { return "" }
        return String(format: "%.\(places)f", value)
    }

    /// The level word when it is an `L` and one digit, else an empty text.
    private static func levelText(_ level: String?) -> String {
        guard let level, isLevelWord(level) else { return "" }
        return level
    }

    /// True for an `L` followed by one ASCII digit (Windows `LevelPattern`, `^L[0-9]$`).
    private static func isLevelWord(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 2, bytes[0] == UInt8(ascii: "L") else { return false }
        return isDigit(bytes[1])
    }

    // MARK: - Reading

    /// Reads one data line (no line break). The rules are those of the Windows reader: 11 fields, `v1`, a time of
    /// the exact form, seconds 1 to 86400, on_battery 0 or 1, a state 0 to 2 or empty, idle 0 to 31536000,
    /// processor 0 to 100, device and measured power 0 to 10000, battery power -10000 to 10000, a level word or empty.
    /// Numbers may not be `NaN`, infinite, hexadecimal or have spaces.
    /// - Returns: The row, or nil when the line is not a good row of the history.
    public static func parse(_ line: String) -> HistoryRow? {
        guard line.utf8.count <= maxLineBytes else { return nil }
        let parts = line.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == fieldCount, parts[0] == "v1", parts[3] == "0" || parts[3] == "1" else { return nil }
        guard let end = HistoryTime.parseStamp(String(parts[1])), let seconds = wholeSeconds(parts[2]) else { return nil }
        let state = stateField(parts[4])
        let idle = number(parts[5], 0, maxIdleSeconds)
        let cpu = number(parts[6], 0, 100)
        let device = number(parts[7], 0, maxWatts)
        let measured = number(parts[8], 0, maxWatts)
        let battery = number(parts[9], -maxWatts, maxWatts)
        let level = levelField(parts[10])
        guard state.isValid, idle.isValid, cpu.isValid, device.isValid, measured.isValid, battery.isValid, level.isValid
        else { return nil }
        return HistoryRow(
            endUTC: end, seconds: seconds, onBattery: parts[3] == "1", state: state.value, idleSeconds: idle.value,
            cpuPercent: cpu.value, deviceW: device.value, measuredW: measured.value, batteryW: battery.value,
            level: level.value)
    }

    /// Reads the seconds: digits only, 1 to 86400.
    private static func wholeSeconds(_ text: Substring) -> Int? {
        guard text.utf8.count <= 6, !text.isEmpty, text.utf8.allSatisfy(isDigit), let value = Int(text) else { return nil }
        return value >= 1 && value <= maxSeconds ? value : nil
    }

    /// Reads the state: empty, 0, 1 or 2.
    private static func stateField(_ text: Substring) -> Field<ActivityState> {
        switch text {
        case "": return .empty
        case "0": return .some(.unused)
        case "1": return .some(.idle)
        case "2": return .some(.active)
        default: return .bad
        }
    }

    /// Reads an optional number between `low` and `high`.
    private static func number(_ text: Substring, _ low: Double, _ high: Double) -> Field<Double> {
        guard !text.isEmpty else { return .empty }
        guard text.utf8.allSatisfy(isNumberByte), let value = Double(text), value.isFinite else { return .bad }
        return value >= low && value <= high ? .some(value) : .bad
    }

    /// Reads the level: empty or an `L` and one digit.
    private static func levelField(_ text: Substring) -> Field<String> {
        guard !text.isEmpty else { return .empty }
        return isLevelWord(String(text)) ? .some(String(text)) : .bad
    }

    /// True for the ASCII characters 0 to 9.
    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    /// True for the characters a plain decimal number may have: digits, a sign, a point and an exponent.
    private static func isNumberByte(_ byte: UInt8) -> Bool {
        isDigit(byte) || "+-.eE".utf8.contains(byte)
    }
}
