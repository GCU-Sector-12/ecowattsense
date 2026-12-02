import Foundation
import Security

/// Where the key for the server is kept. Never in a plain file, never in the app settings.
public protocol SecretStore: Sendable {
    func read() -> String?
    func save(_ secret: String) throws
    func remove()
}

public struct SecretStoreError: Error, LocalizedError, Equatable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    public var errorDescription: String? {
        let text = SecCopyErrorMessageString(status, nil) as String?
        return "The key could not be saved in the Keychain: \(text ?? "error \(status)")"
    }
}

/// The macOS Keychain (login keychain). Only this app can read the item without asking.
public struct KeychainSecretStore: SecretStore {
    private let service: String
    private let account: String

    public init(service: String = "uk.co.ecowattsense.mac", account: String = "server-key") {
        self.service = service
        self.account = account
    }

    public func read() -> String? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimitOne as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        guard let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ secret: String) throws {
        remove()
        var item = identity
        item[kSecValueData as String] = Data(secret.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw SecretStoreError(status: status) }
    }

    public func remove() {
        SecItemDelete(identity as CFDictionary)
    }

    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
