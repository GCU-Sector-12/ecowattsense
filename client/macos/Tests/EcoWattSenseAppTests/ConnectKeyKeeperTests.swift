// Tests of the real key keeper of Connect: it must use the same path as the Save button of the
// key row (ReportingModel.saveKey) and tell the truth when the Keychain refuses. An in-memory
// store stands in for the Keychain. Also the presence check of the key on the Settings page.
import EcoWattSenseCore
import Foundation
import Security
import Testing
@testable import EcoWattSenseApp

private final class MemoryStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var secret: String?
    private let refuses: Bool

    init(refuses: Bool = false) { self.refuses = refuses }

    func read() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return secret
    }

    func save(_ secret: String) throws {
        guard !refuses else { throw SecretStoreError(status: errSecAuthFailed) }
        lock.lock()
        defer { lock.unlock() }
        self.secret = secret
    }

    func remove() {
        lock.lock()
        defer { lock.unlock() }
        secret = nil
    }
}

@MainActor
private func keeper(store: MemoryStore) -> (ReportingKeyKeeper, AppSettings) {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    let reporting = ReportingModel(settings: settings, secrets: store, environment: [:], overrides: LocalOverrides())
    return (ReportingKeyKeeper(reporting: reporting, secrets: store), settings)
}

@MainActor @Test func theKeeperSavesLikeTheSaveButton() {
    let store = MemoryStore()
    let (keeper, settings) = keeper(store: store)
    #expect(keeper.keep("the-key"))
    #expect(store.read() == "the-key")
    #expect(settings.serverKeySaved)
}

@MainActor @Test func theKeeperSaysNoWhenTheKeychainRefuses() {
    let store = MemoryStore(refuses: true)
    let (keeper, settings) = keeper(store: store)
    #expect(!keeper.keep("the-key"))
    #expect(store.read() == nil)
    #expect(!settings.serverKeySaved)
}

@MainActor @Test func aKeyThatIsOnlySpacesIsNotKept() {
    let store = MemoryStore()
    let (keeper, _) = keeper(store: store)
    #expect(!keeper.keep("   "))
}

// MARK: - The key on the Settings page

@Test func theKeychainAnswerBecomesSetNotSetOrUnknown() {
    #expect(KeyPresence(status: errSecSuccess) == .set)
    #expect(KeyPresence(status: errSecItemNotFound) == .notSet)
}

@Test func anyOtherKeychainAnswerIsUnknownNeverNotSet() {
    #expect(KeyPresence(status: errSecAuthFailed) == .unknown)
    #expect(KeyPresence(status: errSecInteractionNotAllowed) == .unknown)
    #expect(KeyPresence(status: errSecNotAvailable) == .unknown)
    #expect(KeyPresence(status: -1) == .unknown)
}

// MARK: - The name keeper

@MainActor @Test func theNameKeeperSavesLikeTheNameRow() {
    let store = MemoryStore()
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    let reporting = ReportingModel(settings: settings, secrets: store, environment: [:], overrides: LocalOverrides())
    let names = ReportingNameKeeper(reporting: reporting, settings: settings)
    #expect(names.storedName == nil)
    #expect(names.keep(name: "Lab 1 PC 03"))
    #expect(settings.deviceName == "Lab 1 PC 03")
    #expect(names.storedName == "Lab 1 PC 03")
}
