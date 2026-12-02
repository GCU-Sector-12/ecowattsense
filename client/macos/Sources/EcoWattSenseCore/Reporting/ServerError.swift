import Foundation

/// Why talking to the server did not work. Each case has its own message and its own way of waiting.
public enum ServerError: Error, Equatable, Sendable {
    /// The Mac has no network (Wi-Fi off or not connected).
    case noNetwork
    /// The network is there, but the server cannot be reached: DNS, timeout, refused, tunnel down, 5xx.
    case unreachable
    /// The secure connection failed (certificate). We never skip this check.
    case secureConnectionFailed
    /// Something answered, but it is not our server: a login page of a public Wi-Fi, a proxy, a wrong address.
    case notOurServer
    case maintenance(retryAfter: TimeInterval?)
    case wrongKey
    /// The server cannot use what we sent (status 422). A bug on our side, so we do not repeat it.
    case rejected
    case tooManyRequests(retryAfter: TimeInterval?)
    case serverError(status: Int)

    /// The words the user reads.
    public var message: String {
        switch self {
        case .noNetwork: "This Mac has no network."
        case .unreachable: "The server cannot be reached."
        case .secureConnectionFailed: "The secure connection to the server failed."
        case .notOurServer: "A web page or another service answered, not the EcoWattSense server. A public Wi-Fi may ask you to log in."
        case .maintenance: "The server is in maintenance."
        case .wrongKey: "The server did not accept the key."
        case .rejected: "The server refused the data."
        case .tooManyRequests: "The server asked us to slow down."
        case .serverError(let status): "The server has a problem (status \(status))."
        }
    }

    /// Short text for the status line.
    public var title: String {
        switch self {
        case .noNetwork: "No network"
        case .unreachable: "Server unreachable"
        case .secureConnectionFailed: "Secure connection failed"
        case .notOurServer: "Network blocked"
        case .maintenance: "Maintenance"
        case .wrongKey: "Wrong key"
        case .rejected: "Data refused"
        case .tooManyRequests: "Slowing down"
        case .serverError: "Server problem"
        }
    }
}

/// Turns what came back from the network into data or a `ServerError`. No network is used here,
/// so every row of the table can be tested.
public enum ServerResponse {
    /// `data` of a good answer, or the error for a bad one.
    /// A status 200 with a web page is NOT good: a public Wi-Fi login page looks like that.
    public static func check(
        status: Int,
        contentType: String?,
        retryAfter: String?,
        body: Data
    ) throws -> Data {
        switch status {
        case 200...299: return try requireJSON(contentType: contentType, body: body)
        case 401: throw ServerError.wrongKey
        case 422: throw ServerError.rejected
        case 429: throw ServerError.tooManyRequests(retryAfter: seconds(retryAfter))
        case 503: throw ServerError.maintenance(retryAfter: seconds(retryAfter))
        case 404, 405: throw ServerError.notOurServer
        case 500...599: throw ServerError.serverError(status: status)
        default: throw ServerError.notOurServer
        }
    }

    private static func requireJSON(contentType: String?, body: Data) throws -> Data {
        guard let contentType, contentType.lowercased().contains("json") else {
            throw ServerError.notOurServer
        }
        return body
    }

    /// `Retry-After` can also be a date. We only use the number of seconds.
    static func seconds(_ header: String?) -> TimeInterval? {
        guard let header, let value = TimeInterval(header.trimmingCharacters(in: .whitespaces)) else { return nil }
        return max(0, value)
    }

    public static func error(for failure: URLError) -> ServerError {
        switch failure.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            return .noNetwork
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
            .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
            .clientCertificateRequired:
            return .secureConnectionFailed
        default:
            return .unreachable
        }
    }
}
