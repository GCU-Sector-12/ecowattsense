import Foundation
import Testing
@testable import EcoWattSenseCore

/// Uses the real login keychain, with a service name only this test knows, and removes it at the end.
/// Run on the Mac of a developer: a CI machine without a keychain would fail here.
@Test func theRealKeychainKeepsReplacesAndRemovesAKey() throws {
    let store = KeychainSecretStore(service: "uk.co.ecowattsense.mac.test-\(UUID().uuidString)", account: "server-key")
    defer { store.remove() }

    #expect(store.read() == nil)
    try store.save("first-key")
    #expect(store.read() == "first-key")
    try store.save("second-key")
    #expect(store.read() == "second-key")
    store.remove()
    #expect(store.read() == nil)
}
