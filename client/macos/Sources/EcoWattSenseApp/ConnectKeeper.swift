// The real parts of Connect that touch the Keychain and the Core client: the key keeper (same
// path as the Save button of the key row), the check "is a key in the Keychain" for the Settings
// page, and the wrapper that gives the Core `ConnectClient` to `ConnectModel`.
// Used by ConnectModel (through AppState.connect) and by SuiteSettingsPage.
import AppKit
import EcoWattSenseCore
import Foundation
import os
import Security

/// The service name of the Keychain item of the server key. The same one `ReportingModel` uses by
/// default, so the key row, Connect and the Settings page all see one item.
enum AppKeychain {
    static let account = "server-key"

    static var service: String {
        Bundle.main.bundleIdentifier ?? "uk.co.ecowattsense.mac"
    }

    static func secrets() -> SecretStore {
        KeychainSecretStore(service: service, account: account)
    }
}

/// Is a key in the Keychain? Set, not set, or unknown when the Keychain could not be asked.
enum KeyPresence: Equatable {
    case set
    case notSet
    case unknown

    /// Only "found" and "not found" are answers. Any other status (locked, refused, no Keychain) is unknown,
    /// never "not set".
    init(status: OSStatus) {
        switch status {
        case errSecSuccess: self = .set
        case errSecItemNotFound: self = .notSet
        default: self = .unknown
        }
    }

    /// Asks the Keychain if the item exists. It asks for the attributes only, never for the key itself,
    /// so the key is not read and no password is asked.
    static func ofServerKey() -> KeyPresence {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppKeychain.service,
            kSecAttrAccount as String: AppKeychain.account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        return KeyPresence(status: SecItemCopyMatching(query as CFDictionary, &item))
    }
}

/// Saves the key of Connect with `ReportingModel.saveKey`, the code of the Save button of the key row
/// (Keychain, the "saved" note, and a restart of the sending). `saveKey` does not report a failure, so
/// the keeper reads the item back: only a key that is in the Keychain counts as saved.
@MainActor
struct ReportingKeyKeeper: KeyKeeping {
    let reporting: ReportingModel
    let secrets: SecretStore

    func keep(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        reporting.saveKey(trimmed)
        return secrets.read() == trimmed
    }
}

/// Saves the name of Connect with `ReportingModel.saveDeviceName`, the code of the Save button of the
/// "This Mac" name row (the setting, and the name sent to the server). `saveDeviceName` does not report
/// a failure, so the keeper reads the setting back.
@MainActor
struct ReportingNameKeeper: NameKeeping {
    let reporting: ReportingModel
    let settings: AppSettings

    var storedName: String? {
        DeviceName.clean(settings.deviceName)
    }

    func keep(name: String) -> Bool {
        reporting.saveDeviceName(name)
        return storedName == DeviceName.clean(name)
    }
}

/// The Core client behind the `ConnectRunning` door.
struct CoreConnect: ConnectRunning {
    let client: ConnectClient

    func connect(name: String?, onCode: @Sendable (ConnectShown) -> Void) async -> ConnectOutcome {
        await client.connect(name: name) { code in
            onCode(ConnectShown(userCode: code.userCode, pageURL: code.pageURL, typeURL: code.typeURL))
        }
    }
}

/// The one model of the Settings window, made from the real parts. Its own file keeps
/// `EcoWattSenseApp.swift` as it is.
extension AppState {
    static let connect = ConnectModel.live(reporting: reporting)
}

extension ConnectModel {
    /// The model with the real client, the real Keychain and the default browser.
    static func live(reporting: ReportingModel) -> ConnectModel {
        let files = ReportingModel.launchFiles()
        return ConnectModel(
            makeClient: { liveClient(address: $0, files: files) },
            keeper: ReportingKeyKeeper(reporting: reporting, secrets: AppKeychain.secrets()),
            names: ReportingNameKeeper(reporting: reporting, settings: AppState.settings),
            openPage: { _ = NSWorkspace.shared.open($0) },
            log: { writeLog($0) }
        )
    }

    /// nil when the address is not allowed or the id of this Mac cannot be read.
    private static func liveClient(address: String, files: ClientFiles) -> ConnectRunning? {
        guard let id = try? files.deviceID() else { return nil }
        guard let client = ConnectClient(address: address, deviceID: id, log: { writeLog($0) }) else { return nil }
        return CoreConnect(client: client)
    }

    /// Fixed words only. The Core client and the model never give anything else.
    private nonisolated static func writeLog(_ word: String) {
        Logger(subsystem: "uk.co.ecowattsense", category: "connect").info("\(word, privacy: .public)")
    }
}
