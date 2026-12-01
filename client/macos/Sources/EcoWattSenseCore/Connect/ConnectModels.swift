// The values of "Connect": the Mac asks the server for a client key and the admin approves this
// Mac in the dashboard. These types are what the Settings window gets from `ConnectClient`.
// They never show a key, a code or a request id when they are printed or logged.
import Foundation

/// The server client key, given back once. It prints as "<key>" and is never stored by this module.
public struct ConnectKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The key itself. Give it to the secret store and drop it.
    public let value: String

    public init(_ value: String) {
        self.value = value
    }

    public var description: String { "<key>" }
    public var debugDescription: String { "<key>" }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// What the window shows while the admin approves: the short code and the page to open.
public struct ConnectCode: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The code in the form `ABCD-EFGH`. Show it to the admin.
    public let userCode: String
    /// `<address>/connect?code=<code>`. Open it in the default browser.
    public let pageURL: URL
    /// `<address>/connect`. Shown as the place to type the code when the browser did not open.
    public let typeURL: URL
    /// How long the request lives on the server, in seconds (1 to 3600).
    public let expiresInSeconds: Int

    public var description: String { "<code>" }
    public var debugDescription: String { "<code>" }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }

    /// The page for a code. The code is percent-encoded. Nothing without a code gives the plain page.
    /// - Parameters:
    ///   - address: the server address as `ServerAddress.parse` gives it.
    ///   - code: the code, or nil for the page without a code.
    public static func pageURL(address: URL, code: String?) -> URL? {
        guard var parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else { return nil }
        let prefix = address.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = prefix.isEmpty ? "/connect" : "/\(prefix)/connect"
        parts.query = nil
        parts.fragment = nil
        guard let code else { return parts.url }
        parts.percentEncodedQuery = "code=" + encodeQueryValue(code)
        return parts.url
    }

    /// Only letters, digits and `-._~` stay as they are. Everything else becomes `%XX`.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encodeQueryValue(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}

/// Why Connect did not give a key. Each case has one fixed line for the window.
public enum ConnectFailure: Equatable, Sendable {
    /// No answer, a time-out, a web page instead of JSON, or an answer with wrong values.
    case notAnswered
    /// An old server without Connect (404 or 405 on the first call).
    case notSupported
    case tooManyRequests
    /// The server has no client key to give.
    case noClientKey
    /// The code is gone (404) or its lifetime is over.
    case expired

    /// The one line the user reads. It has no address and no raw error text.
    public var line: String {
        switch self {
        case .notAnswered: "The server did not answer."
        case .notSupported: "This server does not support Connect. Type the key."
        case .tooManyRequests: "Too many requests. Try again in a few minutes."
        case .noClientKey: "The server has no client key set."
        case .expired: "The code has expired. Click Connect again."
        }
    }

    /// A fixed word for the log.
    public var word: String {
        switch self {
        case .notAnswered: "not_answered"
        case .notSupported: "not_supported"
        case .tooManyRequests: "too_many_requests"
        case .noClientKey: "no_client_key"
        case .expired: "expired"
        }
    }
}

/// How one Connect ended.
public enum ConnectOutcome: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// The admin approved. The key is given back to the caller.
    case approved(ConnectKey)
    case failed(ConnectFailure)
    /// The caller cancelled. The window clears its line.
    case cancelled

    /// The one line for the window, or nil when the line is cleared (cancel).
    public var line: String? {
        switch self {
        case .approved: "Connected."
        case .failed(let failure): failure.line
        case .cancelled: nil
        }
    }

    /// A fixed word for the log.
    public var word: String {
        switch self {
        case .approved: "approved"
        case .failed(let failure): failure.word
        case .cancelled: "cancelled"
        }
    }

    public var description: String { "ConnectOutcome(\(word))" }
    public var debugDescription: String { description }
}
