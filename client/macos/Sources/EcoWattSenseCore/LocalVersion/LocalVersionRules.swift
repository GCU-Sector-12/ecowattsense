// LocalVersionRules.swift: the pure rules of the local version listener (SPEC section 9, "Local version"):
// read a request head and build the reply. It is the twin of LocalVersionRules.cs of the Windows client.
// Who uses it: LocalVersionServer.swift (live) and LocalVersionRulesTests.swift (no network).
// Why it exists: the dashboard (a web page) asks the client on the same computer for its version, to show
// Install / Update / Up to date. The only data ever given is the version text. Network input is untrusted:
// every request is checked here, and anything that is not exactly GET or OPTIONS of /version gets an empty 404.
import Foundation

/// The parts of a request that the listener looks at.
public struct LocalVersionRequest: Equatable, Sendable {
    /// The HTTP method, for example GET.
    public let method: String
    /// The request target, for example /version.
    public let path: String
    /// The Origin header, or nil when it is missing.
    public let origin: String?
    /// True when Access-Control-Request-Private-Network is "true" (any case).
    public let privateNetwork: Bool

    public init(method: String, path: String, origin: String?, privateNetwork: Bool) {
        self.method = method
        self.path = path
        self.origin = origin
        self.privateNetwork = privateNetwork
    }
}

/// Reads request heads and builds replies for the local version listener.
public enum LocalVersionRules {
    /// The loopback TCP port of the listener.
    public static let port: UInt16 = 47613

    /// The most bytes of a request head that are read.
    public static let maxHeadBytes = 8192

    private static let headEnd = "\r\n\r\n"
    private static let headEndBytes = Data([13, 10, 13, 10])

    /// Only these origins get the CORS headers, and only on an exact match.
    private static let allowedOrigins: Set<String> = [
        "https://dev.ecowattsense.co.uk",
        "http://localhost:5173",
        "http://127.0.0.1:5173",
    ]

    /// The body of the answer to GET /version.
    private struct VersionBody: Encodable {
        let version: String
    }

    /// Reads the request line and the two headers that matter.
    /// - Parameter head: The request head, with or without the empty line at its end. Nil or empty is refused.
    /// - Returns: The request, or nil when the head is empty, too long or has a bad request line.
    public static func parseHead(_ head: String?) -> LocalVersionRequest? {
        guard let head, !head.isEmpty, head.unicodeScalars.count <= maxHeadBytes else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].components(separatedBy: " ")
        guard isRequestLine(parts) else { return nil }
        let privateNetwork = headerValue(lines, "Access-Control-Request-Private-Network")
        return LocalVersionRequest(
            method: parts[0],
            path: parts[1],
            origin: headerValue(lines, "Origin"),
            privateNetwork: privateNetwork?.lowercased() == "true"
        )
    }

    /// Tells if the three words of a request line are method, a path that starts with "/", and HTTP/1.x.
    private static func isRequestLine(_ parts: [String]) -> Bool {
        parts.count == 3 && !parts[0].isEmpty && parts[1].hasPrefix("/") && parts[2].hasPrefix("HTTP/1.")
    }

    /// Gives the value of one header.
    /// - Parameters:
    ///   - lines: The lines of the head. Line 0 is the request line and is skipped.
    ///   - name: The header name, compared without regard to case.
    /// - Returns: The trimmed value of the first match, or nil.
    private static func headerValue(_ lines: [String], _ name: String) -> String? {
        let pairs = lines.dropFirst().map { $0.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false) }
        let match = pairs.first { $0.count == 2 && isHeader($0[0], named: name) }
        return match.map { $0[1].trimmingCharacters(in: .whitespaces) }
    }

    /// Tells if a header name is the wanted one: spaces at the ends are ignored, case is ignored.
    private static func isHeader(_ text: Substring, named name: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).lowercased() == name.lowercased()
    }

    /// Finds the end of a request head in the bytes read so far.
    /// - Parameter data: The bytes read.
    /// - Returns: True when the empty line that ends the head is present.
    public static func headComplete(_ data: Data) -> Bool {
        data.range(of: headEndBytes) != nil
    }

    /// Cuts the head text out of the bytes read. Each byte is one character (Latin-1), so any bytes can be read.
    /// - Parameter data: The bytes read.
    /// - Returns: The text before the empty line, or nil when the empty line is missing.
    public static func headText(_ data: Data) -> String? {
        guard let end = data.range(of: headEndBytes) else { return nil }
        return String(data: data.subdata(in: data.startIndex..<end.lowerBound), encoding: .isoLatin1)
    }

    /// Makes the version text safe to give: no "+build" suffix and no spaces at the ends.
    /// - Parameter text: The version of the app.
    /// - Returns: The text before the first "+".
    public static func cleanVersion(_ text: String) -> String {
        let cut = text.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return cut.trimmingCharacters(in: .whitespaces)
    }

    /// Builds the full HTTP reply for a request.
    /// - Parameters:
    ///   - request: The parsed request, or nil for a bad one.
    ///   - version: The version text of the app, without a "+build" suffix.
    /// - Returns: 200 with JSON for GET /version, 204 for OPTIONS /version, otherwise an empty 404.
    public static func buildResponse(_ request: LocalVersionRequest?, version: String) -> String {
        guard let request, request.path == "/version" else { return reply("404 Not Found", cors: nil, body: "") }
        if request.method == "GET" { return reply("200 OK", cors: request, body: jsonBody(version)) }
        if request.method == "OPTIONS" { return reply("204 No Content", cors: request, body: nil) }
        return reply("404 Not Found", cors: nil, body: "")
    }

    /// Writes the version as JSON, for example {"version":"1.2.3"}.
    private static func jsonBody(_ version: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = (try? encoder.encode(VersionBody(version: version))) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Writes the status line, the headers and the body.
    /// - Parameters:
    ///   - status: The status code and text.
    ///   - cors: The request that decides the CORS headers, or nil for none.
    ///   - body: The body. Nil means no body and no Content-Length (204).
    /// - Returns: The reply text.
    private static func reply(_ status: String, cors: LocalVersionRequest?, body: String?) -> String {
        var lines = ["HTTP/1.1 " + status, "Connection: close"]
        if let body { lines.append("Content-Length: \(body.utf8.count)") }
        if let body, !body.isEmpty { lines.append("Content-Type: application/json") }
        lines.append(contentsOf: corsLines(cors))
        return lines.joined(separator: "\r\n") + headEnd + (body ?? "")
    }

    /// Gives the CORS headers for a request.
    /// - Parameter request: The request, or nil.
    /// - Returns: No lines unless the Origin is exactly one of the allowed origins.
    private static func corsLines(_ request: LocalVersionRequest?) -> [String] {
        guard let request, let origin = request.origin, allowedOrigins.contains(origin) else { return [] }
        var lines = [
            "Access-Control-Allow-Origin: " + origin,
            "Vary: Origin",
            "Access-Control-Allow-Methods: GET",
            "Access-Control-Max-Age: 600",
        ]
        if request.privateNetwork { lines.append("Access-Control-Allow-Private-Network: true") }
        return lines
    }
}
