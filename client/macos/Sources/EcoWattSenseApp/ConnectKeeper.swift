// Skeleton for the red run.
import EcoWattSenseCore
import Foundation

enum KeyPresence: Equatable {
    case set, notSet, unknown
    init(status: OSStatus) { self = .unknown }
}

@MainActor
struct ReportingKeyKeeper: KeyKeeping {
    init(reporting: ReportingModel, secrets: SecretStore) {}
    func keep(_ key: String) -> Bool { false }
}
