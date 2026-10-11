import Foundation

/// What the client asks of the server. Tests use a fake one.
public protocol ServerAPI: Sendable {
    func fetchSettings() async throws -> ServerSettings
    /// Registers this computer with its name, or changes the name. The same call does both.
    func registerDevice(_ id: UUID, _ registration: DeviceRegistration) async throws -> DeviceAnswer
    func send(_ reports: [Report]) async throws -> [ReportResult]
    func ping(_ request: PingRequest) async throws -> PingAnswer
}

/// Where the server is. A key sent over plain HTTP could be read on the way, so `http` is only
/// allowed for this Mac and the local network.
public enum ServerAddress {
    public static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var parts = URLComponents(string: withScheme), let host = parts.host, !host.isEmpty else { return nil }
        guard allowed(scheme: parts.scheme, host: host) else { return nil }
        parts.path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = parts.path.isEmpty ? "" : "/\(parts.path)"
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    private static func allowed(scheme: String?, host: String) -> Bool {
        if scheme == "https" { return true }
        return scheme == "http" && isLocal(host: host)
    }

    /// This Mac, or a name only the local network knows.
    public static func isLocal(host: String) -> Bool {
        let name = host.lowercased()
        return name == "localhost" || name == "127.0.0.1" || name == "::1" || name == "[::1]" || name.hasSuffix(".local")
    }
}

/// The real server, over HTTP(S). The key travels in the `X-EWS-Key` header.
public struct HTTPServerAPI: ServerAPI {
    private let baseURL: URL
    private let key: String
    private let session: URLSession

    public init(baseURL: URL, key: String, session: URLSession = HTTPServerAPI.makeSession()) {
        self.baseURL = baseURL
        self.key = key
        self.session = session
    }

    /// Fails fast when the network is gone. The engine decides when to try again.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }

    public var isLocal: Bool {
        ServerAddress.isLocal(host: baseURL.host ?? "")
    }

    public func fetchSettings() async throws -> ServerSettings {
        let data = try await perform(path: "api/settings", method: "GET", body: nil)
        return try decode(ServerSettings.self, from: data)
    }

    public func registerDevice(_ id: UUID, _ registration: DeviceRegistration) async throws -> DeviceAnswer {
        let body = try Wire.encoder().encode(registration)
        let data = try await perform(path: "api/devices/\(id.uuidString.lowercased())", method: "PUT", body: body)
        return try decode(DeviceAnswer.self, from: data)
    }

    public func send(_ reports: [Report]) async throws -> [ReportResult] {
        let body = try Wire.encoder().encode(ReportBatch(reports: reports))
        let data = try await perform(path: "api/reports", method: "POST", body: body)
        return try decode(ReportsAnswer.self, from: data).results
    }

    public func ping(_ request: PingRequest) async throws -> PingAnswer {
        let body = try Wire.encoder().encode(request)
        let data = try await perform(path: "api/ping", method: "POST", body: body)
        return try decode(PingAnswer.self, from: data)
    }

    func makeRequest(path: String, method: String, body: Data?) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.httpBody = body
        request.setValue(key, forHTTPHeaderField: "X-EWS-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard body != nil else { return request }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func perform(path: String, method: String, body: Data?) async throws -> Data {
        let request = makeRequest(path: path, method: method, body: body)
        do {
            let (data, response) = try await session.data(for: request)
            return try check(response, data)
        } catch let failure as URLError where failure.code == .cancelled {
            throw CancellationError()
        } catch let failure as URLError {
            throw ServerResponse.error(for: failure)
        }
    }

    private func check(_ response: URLResponse, _ data: Data) throws -> Data {
        guard let http = response as? HTTPURLResponse else { throw ServerError.notOurServer }
        return try ServerResponse.check(
            status: http.statusCode,
            contentType: http.value(forHTTPHeaderField: "Content-Type"),
            retryAfter: http.value(forHTTPHeaderField: "Retry-After"),
            body: data
        )
    }

    /// JSON that is not what we expect is not our server either.
    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try Wire.decoder().decode(type, from: data)
        } catch {
            throw ServerError.notOurServer
        }
    }
}
