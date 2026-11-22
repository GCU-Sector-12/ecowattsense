// HistoryTime.swift: the time and date texts of the history files, made without DateFormatter or locale.
// Who uses it: HistoryRowFormat (the `ts_utc` field), HistoryFileWriter and HistoryReader (the file names).
// The forms are the Windows ones: `2026-11-14T10:05:00Z` for a time and `2026-11-14.csv` for a file.
import Foundation

/// UTC time texts and day numbers. All functions are pure.
enum HistoryTime {
    /// 9999-12-31T23:59:59Z, the last second the text form can hold (the Windows writer clamps to it too).
    static let lastSecond = 253_402_300_799
    private static let secondsPerDay = 86_400
    private static let stampLength = 20
    private static let dateLength = 10
    private static let fileNameLength = 14

    /// The whole seconds since 1970 of a time, cut down and held between 0 and `lastSecond`.
    /// A time that is not a number gives 0.
    static func unixSeconds(_ date: Date) -> Int {
        let raw = date.timeIntervalSince1970
        guard raw.isFinite else { return 0 }
        return Int(min(max(raw.rounded(.down), 0), Double(lastSecond)))
    }

    /// True when a time can be used by the history (a finite time between 1970 and the year 9999).
    static func isUsable(_ date: Date) -> Bool {
        let raw = date.timeIntervalSince1970
        return raw.isFinite && raw >= 0 && raw <= Double(lastSecond)
    }

    /// The day number of a time: whole days since 1970-01-01 in UTC.
    static func dayNumber(_ date: Date) -> Int {
        unixSeconds(date) / secondsPerDay
    }

    /// The time as `yyyy-MM-ddTHH:mm:ssZ` in UTC. The fraction of a second is cut off.
    static func stamp(_ date: Date) -> String {
        let seconds = unixSeconds(date)
        let second = seconds % secondsPerDay
        let (year, month, day) = civil(fromDays: seconds / secondsPerDay)
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02dZ", year, month, day, second / 3600, (second % 3600) / 60, second % 60)
    }

    /// The UTC date of a time as `yyyy-MM-dd`.
    static func dayName(_ date: Date) -> String {
        let (year, month, day) = civil(fromDays: dayNumber(date))
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Reads a time written as `yyyy-MM-ddTHH:mm:ssZ`. Everything else is refused: a wrong length, a space or a
    /// sign, a month or day that does not exist, hour 24, second 60.
    /// - Returns: The time, or nil when the text is not exactly that form.
    static func parseStamp(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        guard bytes.count == stampLength, bytes[10] == ascii("T"), bytes[13] == ascii(":"), bytes[16] == ascii(":"),
            bytes[19] == ascii("Z")
        else { return nil }
        guard let days = parseDate(Array(bytes[0..<dateLength])) else { return nil }
        guard let hour = number(bytes, 11, 2), let minute = number(bytes, 14, 2), let second = number(bytes, 17, 2)
        else { return nil }
        guard hour < 24, minute < 60, second < 60 else { return nil }
        return Date(timeIntervalSince1970: Double(days * secondsPerDay + hour * 3600 + minute * 60 + second))
    }

    /// Reads a history file name, exactly `yyyy-MM-dd.csv` with a real date and a lower case `csv`.
    /// - Returns: The day number of the date, or nil when the name is anything else.
    static func parseDayFileName(_ name: String) -> Int? {
        let bytes = Array(name.utf8)
        guard bytes.count == fileNameLength, Array(bytes[dateLength...]) == Array(".csv".utf8) else { return nil }
        return parseDate(Array(bytes[0..<dateLength]))
    }

    /// Reads ten bytes `yyyy-MM-dd` (year 1970 to 9999, a real calendar day) into a day number.
    private static func parseDate(_ bytes: [UInt8]) -> Int? {
        guard bytes.count == dateLength, bytes[4] == ascii("-"), bytes[7] == ascii("-") else { return nil }
        guard let year = number(bytes, 0, 4), let month = number(bytes, 5, 2), let day = number(bytes, 8, 2) else { return nil }
        guard year >= 1970, month >= 1, month <= 12, day >= 1, day <= daysIn(month: month, year: year) else { return nil }
        return days(fromYear: year, month: month, day: day)
    }

    /// Reads `count` ASCII digits that start at `start` as a whole number, or nil when one of them is not a digit.
    private static func number(_ bytes: [UInt8], _ start: Int, _ count: Int) -> Int? {
        let part = bytes[start..<(start + count)]
        guard part.allSatisfy(isDigit) else { return nil }
        return Int(String(decoding: part, as: UTF8.self))
    }

    /// True for the ASCII characters 0 to 9.
    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= ascii("0") && byte <= ascii("9")
    }

    /// The ASCII code of one character.
    private static func ascii(_ character: Character) -> UInt8 {
        character.asciiValue ?? 0
    }

    /// The number of days of a month of the Gregorian calendar.
    private static func daysIn(month: Int, year: Int) -> Int {
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return lengths[month - 1]
    }

    /// Day number (days since 1970-01-01) of a civil date. The algorithm is the usual one for the proleptic
    /// Gregorian calendar, the same as in the Windows `FormatUtcTime`.
    private static func days(fromYear year: Int, month: Int, day: Int) -> Int {
        let shiftedYear = month <= 2 ? year - 1 : year
        let era = (shiftedYear >= 0 ? shiftedYear : shiftedYear - 399) / 400
        let yearOfEra = shiftedYear - era * 400
        let shiftedMonth = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The civil date (year, month, day) of a day number. The reverse of `days(fromYear:month:day:)`.
    private static func civil(fromDays days: Int) -> (Int, Int, Int) {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}
