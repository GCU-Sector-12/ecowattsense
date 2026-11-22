// CardTexts.swift: the words on the cards of the window "This computer". Values in, text out, so every
// state of a card can be tested without a window (CardTextsTests). The wording is the one of the Windows
// client (ViewerText.cs, SendNowState.cs); a value that is not known reads "Unknown", never 0.
// Used by the card views in ThisComputerCards.swift and ThisComputerPage.swift.
import EcoWattSenseCore
import Foundation

/// Small formatting helpers shared by the cards.
enum CardText {
    /// The text of a value that is not known.
    static let unknown = "Unknown"

    /// "12.3 W". "Unknown" for nil, a negative value, NaN or infinity.
    static func watts(_ watts: Double?) -> String {
        guard let watts, watts.isFinite, watts >= 0 else { return unknown }
        return String(format: "%.1f W", watts)
    }

    /// "0.42 kWh". With `measuredOnly` the note " (processor and memory only)" follows a known value.
    static func kwh(_ kwh: Double?, measuredOnly: Bool = false) -> String {
        guard let kwh, kwh.isFinite, kwh >= 0 else { return unknown }
        let text = String(format: "%.2f kWh", kwh)
        return measuredOnly ? text + " (processor and memory only)" : text
    }

    /// "10:05" in the given zone.
    static func clock(_ date: Date, timeZone: TimeZone) -> String {
        formatted(date, "HH:mm", timeZone)
    }

    /// "14 Nov 10:05" in the given zone, with English month names whatever the language of the Mac.
    static func dayAndClock(_ date: Date, timeZone: TimeZone) -> String {
        formatted(date, "d MMM HH:mm", timeZone)
    }

    private static func formatted(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// The first 8 characters of the text of the device id, in lower case, when they are all hexadecimal digits.
    /// The text comes from a file, so anything else (too short, other characters) gives "Unknown".
    static func shortID(fileText: String?) -> String {
        let text = (fileText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let head = String(text.prefix(8))
        let isHex = head.count == 8 && head.allSatisfy(\.isHexDigit)
        return isHex ? head.lowercased() : unknown
    }

    /// The text of the device id in the JSON of `device.json` (`{"device_id": "..."}`), or nil when the file is missing or wrong.
    static func deviceID(fromJSON data: Data?) -> String? {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["device_id"] as? String
    }

    /// The row with the newest end time. The reader gives rows oldest first, but a test or a caller may not.
    static func newestRow(_ rows: [HistoryRow]) -> HistoryRow? {
        rows.max { $0.endUTC < $1.endUTC }
    }
}

// MARK: - Monitoring

/// The Monitoring card: the word, the dot and the line "Last measurement".
struct MonitoringText: Equatable {
    /// "Measuring", "Not measuring" or "Demo data".
    let word: String
    /// True while the app really measures. The dot takes the running color then, else the stopped one.
    let isRunning: Bool
    /// "Last measurement 10:05", or "Last measurement unknown" without a history row.
    let lastMeasurement: String

    /// - Parameters:
    ///   - isDemo: The numbers are made up (`-demo YES`). They are not measured, so the dot is stopped.
    ///   - hasWholeMac: The whole Mac reading arrives.
    ///   - rows: The history rows of the last 24 hours, any order.
    ///   - timeZone: The zone of the clock time.
    static func make(isDemo: Bool, hasWholeMac: Bool, rows: [HistoryRow], timeZone: TimeZone) -> MonitoringText {
        MonitoringText(
            word: isDemo ? "Demo data" : (hasWholeMac ? "Measuring" : "Not measuring"),
            isRunning: hasWholeMac && !isDemo,
            lastMeasurement: lastLine(rows, timeZone))
    }

    private static func lastLine(_ rows: [HistoryRow], _ timeZone: TimeZone) -> String {
        guard let newest = CardText.newestRow(rows) else { return "Last measurement unknown" }
        return "Last measurement " + CardText.clock(newest.endUTC, timeZone: timeZone)
    }
}

// MARK: - Level

/// The Level card. The Mac reads the whole computer (L1) or only parts of it (L4).
struct LevelText: Equatable {
    let value: String
    let line: String

    /// - Parameters:
    ///   - hasWholeMac: The whole Mac reading arrives.
    ///   - hasOtherReading: Something else was read, or the whole Mac reading was tried and failed (L4).
    static func make(hasWholeMac: Bool, hasOtherReading: Bool) -> LevelText {
        if hasWholeMac { return LevelText(value: "L1", line: "Whole computer measured") }
        if hasOtherReading { return LevelText(value: "L4", line: "Not measured; the server estimates") }
        return LevelText(value: CardText.unknown, line: "No level reported yet")
    }
}

// MARK: - Power

/// What the live source knows right now. Used before the first history row, and when the newest row is stale.
struct LiveReading: Equatable {
    /// Power of the whole Mac in watts.
    var wholeMacWatts: Double?
    /// Power of the chips (processor and memory) in watts, when the whole Mac is not known.
    var chipWatts: Double?
    /// True on battery, false on mains, nil when not known.
    var onBattery: Bool?
}

/// The Power card: the value, the note, the row "Today" and the row "Source".
struct PowerText: Equatable {
    let value: String
    /// "Processor and memory only." when the shown power is not the whole Mac, else empty.
    let note: String
    let today: String
    let source: String

    static let measuredOnlyNote = "Processor and memory only."

    /// - Parameters:
    ///   - rows: The history rows of the last 24 hours, any order. No rows (also when the read failed) is unknown.
    ///   - now: The current time. A row that ended 3 minutes ago or more is not the power now.
    ///   - timeZone: The zone that says where today ends.
    ///   - live: The live reading, used when no fresh row exists.
    static func make(rows: [HistoryRow], now: Date, timeZone: TimeZone, live: LiveReading) -> PowerText {
        let reading = HistorySummary.powerNow(rows: rows, now: now)
        let fromRow = reading.watts != nil
        let watts = fromRow ? reading.watts : (live.wholeMacWatts ?? live.chipWatts)
        let measuredOnly = fromRow ? reading.measuredOnly : (live.wholeMacWatts == nil && live.chipWatts != nil)
        let onBattery = fromRow ? CardText.newestRow(rows)?.onBattery : live.onBattery
        let today = HistorySummary.energyToday(rows: rows, now: now, timeZone: timeZone)
        return PowerText(
            value: CardText.watts(watts),
            note: measuredOnly ? measuredOnlyNote : "",
            today: CardText.kwh(today.kwh, measuredOnly: measuredOnly || today.includesMeasuredOnly),
            source: sourceWord(onBattery))
    }

    private static func sourceWord(_ onBattery: Bool?) -> String {
        guard let onBattery else { return CardText.unknown }
        return onBattery ? "Battery" : "Mains"
    }
}

// MARK: - Last report

/// The Last report card: the value and the line about the waiting reports.
struct LastReportText: Equatable {
    let value: String
    /// "Waiting to send: N reports" or "All reports sent."; empty when sending is off.
    let note: String

    /// - Parameters:
    ///   - sendingOn: "Send reports" is on and the server address and key are set.
    ///   - lastSuccess: The time of the last good contact with the server, or nil.
    ///   - status: How the connection stands now. It gives the result word.
    ///   - waiting: How many reports wait for the server.
    ///   - timeZone: The zone of the time.
    static func make(sendingOn: Bool, lastSuccess: Date?, status: SyncStatus, waiting: Int, timeZone: TimeZone) -> LastReportText {
        guard sendingOn else { return LastReportText(value: "Sending is off", note: "") }
        let note = SendNowState.queueLine(waiting)
        guard let lastSuccess else { return LastReportText(value: "Waiting for the first report", note: note) }
        let when = CardText.dayAndClock(lastSuccess, timeZone: timeZone)
        return LastReportText(value: "\(when) (\(resultWord(status)))", note: note)
    }

    /// The words of the Windows status file: ok, network, unauthorised, rejected, server_error.
    static func resultWord(_ status: SyncStatus) -> String {
        switch status {
        case .idle, .connecting, .connected: "ok"
        case .noNetwork: "network"
        case .failing(let error): word(of: error)
        }
    }

    private static func word(of error: ServerError) -> String {
        switch error {
        case .wrongKey: "unauthorised"
        case .rejected: "rejected"
        case .serverError: "server_error"
        default: "network"
        }
    }
}
