// Skeleton for the red run.
import EcoWattSenseCore
import Foundation

struct SuiteSettingsFacts {
    var serverSettings = ServerSettings.standard
    var lastCheck: Date?
    var address = ""
    var key = KeyPresence.unknown
    var sendingOn = false
    var deviceName = ""
    var clientVersion: String?
    var dataFolder = ""
    var timeZone = TimeZone.current

    @MainActor
    static func make(settings: AppSettings, state: SyncState, key: KeyPresence, clientVersion: String?, dataFolder: String, timeZone: TimeZone = .current) -> SuiteSettingsFacts {
        SuiteSettingsFacts()
    }
}

struct SuiteSettingsText {
    init(_ facts: SuiteSettingsFacts) {}
    var sourceLine: String { "" }
    var address: String { "" }
    var key: String { "" }
    var sending: String { "" }
    var computerName: String { "" }
    var deviceType: String { "" }
    var reportInterval: String { "" }
    var idleAfter: String { "" }
    var unusedAfter: String { "" }
    var clientVersion: String { "" }
    var dataFolder: String { "" }
    static func minutes(_ seconds: Int?) -> String { "" }
}
