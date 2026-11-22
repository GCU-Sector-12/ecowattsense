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

    /// The end of the wait, or nil while the admin has not approved yet.
    var outcome: ConnectOutcome? {
        switch self {
        case .pending: nil
        case .approved(let key): .approved(key)
        }
    }
}

/// The checks. Each gives nil for an answer that is not what the contract says, and the client
/// then says "The server did not answer.".
enum ConnectAnswers {
    static let requestIDLength = 20...100
    static let lifetimeRange = 1...3600
    static let maxKeyLength = 200
    /// The letters of a code: no I, O, 0 and 1.
    private static let codeLetters = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    private static let forbiddenInKey = CharacterSet.controlCharacters.union(.newlines)

    private struct RawStart: Decodable {
        let requestID: String
        let userCode: String
        let expiresInSeconds: Int

        enum CodingKeys: String, CodingKey {
            case requestID = "request_id"
            case userCode = "user_code"
            case expiresInSeconds = "expires_in_seconds"
        }
    }

    private struct RawClaim: Decodable {
        let status: String
        let clientKey: String?

        enum CodingKeys: String, CodingKey {
            case status
            case clientKey = "client_key"
        }
    }

    /// The answer of `POST /api/connect/requests`.
    static func start(from data: Data) -> ConnectStartAnswer? {
        guard let raw = try? Wire.decoder().decode(RawStart.self, from: data) else { return nil }
        guard requestIDLength.contains(raw.requestID.unicodeScalars.count) else { return nil }
        guard isUserCode(raw.userCode), lifetimeRange.contains(raw.expiresInSeconds) else { return nil }
        return ConnectStartAnswer(requestID: raw.requestID, userCode: raw.userCode, expiresInSeconds: raw.expiresInSeconds)
    }

    /// The answer of `POST /api/connect/claim`.
    static func claim(from data: Data) -> ConnectClaimAnswer? {
        guard let raw = try? Wire.decoder().decode(RawClaim.self, from: data) else { return nil }
        switch raw.status {
        case "pending": return .pending
        case "approved": return approved(key: raw.clientKey)
        default: return nil
        }
    }

    /// `ABCD-EFGH`: eight letters from the allowed set, one hyphen after the fourth.
    static func isUserCode(_ text: String) -> Bool {
        let characters = Array(text)
        guard characters.count == 9, characters[4] == "-" else { return false }
        return (characters[0..<4] + characters[5..<9]).allSatisfy(codeLetters.contains)
    }

    private static func approved(key: String?) -> ConnectClaimAnswer? {
        guard let key, isUsableKey(key) else { return nil }
        return .approved(ConnectKey(key))
    }

    /// Not empty, at most 200 characters, no control character and no line break.
    private static func isUsableKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.unicodeScalars.count <= maxKeyLength else { return false }
        return !key.unicodeScalars.contains(where: forbiddenInKey.contains)
    }
}
