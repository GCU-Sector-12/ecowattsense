// The texts of the read-only Settings page of the main window (SuiteSettingsPage). They are made
// from plain values (`SuiteSettingsFacts`), so a test can check each state without a window.
// The words are the ones of the Windows client: "Not set", "Server key is set", "unknown", "5 min".
import EcoWattSenseCore
import Foundation

/// The values the page needs, gathered once. A value the app does not know stays empty or nil.
struct SuiteSettingsFacts {
    /// The settings in force. Version 0 (`ServerSettings.standard`) means no server has answered.
    var serverSettings = ServerSettings.standard
    /// When the server was last reached with success, if ever.
    var lastCheck: Date?
    var address = ""
    var key = KeyPresence.unknown
    var sendingOn = false
    var deviceName = ""
    var clientVersion: String?
    var dataFolder = ""
    /// The zone of the clock time in the first line. The computer's own zone on the page.
    var timeZone = TimeZone.current

    /// Gathers the facts from the settings and the state of the sending.
    @MainActor
    static func make(
        settings: AppSettings,
        state: SyncState,
        key: KeyPresence,
        clientVersion: String?,
        dataFolder: String,
        timeZone: TimeZone = .current
    ) -> SuiteSettingsFacts {
        SuiteSettingsFacts(
            serverSettings: state.settings,
            lastCheck: state.lastSuccess,
            address: settings.serverURL,
            key: key,
            sendingOn: settings.sendReports,
            deviceName: settings.deviceName,
            clientVersion: clientVersion,
            dataFolder: dataFolder,
            timeZone: timeZone
        )
    }
}

/// One line of text for each thing the page shows.
struct SuiteSettingsText {
    static let unknown = "unknown"
    static let notSet = "Not set"
    static let localSettings = "Local settings (not read from the server yet)"

    private let facts: SuiteSettingsFacts

    init(_ facts: SuiteSettingsFacts) {
        self.facts = facts
    }

    /// The line under the title: where the settings come from.
    var sourceLine: String {
        guard facts.serverSettings.isFromServer else { return Self.localSettings }
        let version = facts.serverSettings.settingsVersion
        return "Settings from the server, version \(version), checked \(clock(facts.lastCheck))"
    }

    var address: String {
        let trimmed = facts.address.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.notSet : trimmed
    }

    /// Never the key itself.
    var key: String {
        switch facts.key {
        case .set: "Server key is set"
        case .notSet: "Server key is not set"
        case .unknown: Self.unknown
        }
    }

    var sending: String {
        facts.sendingOn ? "On" : "Off"
    }

    var computerName: String {
        let trimmed = facts.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.notSet : trimmed
    }

    /// A Mac reports itself as a laptop (`DeviceRegistration`), so this is known.
    var deviceType: String {
        DeviceRegistration(deviceName: nil).deviceType.capitalized
    }

    var reportInterval: String {
        Self.minutes(serverSeconds(facts.serverSettings.reportIntervalSeconds))
    }

    var idleAfter: String {
        Self.minutes(serverSeconds(facts.serverSettings.idleThresholdSeconds))
    }

    var unusedAfter: String {
        Self.minutes(serverSeconds(facts.serverSettings.unusedThresholdSeconds))
    }

    var clientVersion: String {
        guard let version = facts.clientVersion, !version.isEmpty else { return Self.unknown }
        return version
    }

    var dataFolder: String {
        facts.dataFolder.isEmpty ? Self.unknown : facts.dataFolder
    }

    /// Seconds as minutes with up to two decimals ("5 min", "2.5 min"). A missing, zero, negative or
    /// absurd value is "unknown" (the value may come from a file on disk).
    static func minutes(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0, seconds <= maxSeconds else { return unknown }
        let value = (Double(seconds) / 60 * 100).rounded() / 100
        let text = value == value.rounded() ? String(Int(value)) : String(value)
        return "\(text) min"
    }

    /// One day. Longer than any interval or threshold of the server.
    private static let maxSeconds = 86_400

    /// The server's numbers count only after a server has answered. Before that they are the
    /// built-in defaults, and the page does not know the real ones.
    private func serverSeconds(_ seconds: Int) -> Int? {
        facts.serverSettings.isFromServer ? seconds : nil
    }

    private func clock(_ date: Date?) -> String {
        guard let date else { return Self.unknown }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = facts.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
