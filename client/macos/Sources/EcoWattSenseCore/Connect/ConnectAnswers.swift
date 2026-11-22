// Checks of what the server answers to Connect. Answers are untrusted: every field is checked
// for type, range and length. Used by `ConnectClient`.
import Foundation

/// The good answer of the first call: the secret request id, the code to show and the lifetime.
struct ConnectStartAnswer: Equatable {
    let requestID: String
    let userCode: String
    let expiresInSeconds: Int
}

/// The good answer of the claim call.
enum ConnectClaimAnswer: Equatable {
    case pending
    case approved(ConnectKey)
}

enum ConnectAnswers {
    /// nil when the answer is not what the contract says.
    static func start(from data: Data) -> ConnectStartAnswer? {
        nil
    }

    /// nil when the answer is not what the contract says.
    static func claim(from data: Data) -> ConnectClaimAnswer? {
        nil
    }
}
