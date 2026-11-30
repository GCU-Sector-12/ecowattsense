// Test helpers for the Connect tests: a fake network that answers from a script, and a fake
// pause that only writes down the seconds. No test here touches a real network or sleeps.
import Foundation
import Testing
@testable import EcoWattSenseCore

/// Answers requests from a script. A script belongs to one host and one path, and each test uses
/// its own host, so tests that run at the same time do not meet each other's answers.
/// The replies of a script are used in order. The last one repeats.
final class ConnectStubProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        let status: Int
        let type: String?
        let body: String
        let failure: URLError?

        static func json(_ status: Int, _ body: String) -> Reply {
            Reply(status: status, type: "application/json", body: body, failure: nil)
        }

        static func json(_ body: String) -> Reply {
            json(200, body)
        }

        static func page(_ body: String) -> Reply {
            Reply(status: 200, type: "text/html", body: body, failure: nil)
        }

        static func fail(_ code: URLError.Code) -> Reply {
            Reply(status: 0, type: nil, body: "", failure: URLError(code))
        }
    }

    nonisolated(unsafe) private static var scripts: [String: [Reply]] = [:]
    nonisolated(unsafe) private static var used: [String: Int] = [:]
    nonisolated(unsafe) private static var seen: [String: [URLRequest]] = [:]
    private static let lock = NSLock()

    static func script(host: String, path: String, _ replies: [Reply]) {
        lock.lock()
        defer { lock.unlock() }
        scripts["\(host)\(path)"] = replies
    }

    /// The requests the host got, in order, with their bodies.
    static func requests(host: String) -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen[host] ?? []
    }

    static func requests(host: String, path: String) -> [URLRequest] {
        requests(host: host).filter { $0.url?.path == path }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// The next reply of the script, or nil when there is none.
    private static func nextReply(for request: URLRequest) -> Reply? {
        lock.lock()
        defer { lock.unlock() }
        let host = request.url?.host ?? ""
        seen[host, default: []].append(withBody(request))
        let key = "\(host)\(request.url?.path ?? "")"
        guard let replies = scripts[key], !replies.isEmpty else { return nil }
        let index = used[key, default: 0]
        used[key] = index + 1
        return replies[min(index, replies.count - 1)]
    }

    override func startLoading() {
        guard let reply = Self.nextReply(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        var headers: [String: String] = [:]
        headers["Content-Type"] = reply.type
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// A request body arrives as a stream inside a URLProtocol. Read it so the test can look at it.
    private static func withBody(_ request: URLRequest) -> URLRequest {
        guard let stream = request.httpBodyStream else { return request }
        var copy = request
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        var count = 1
        while count > 0 && stream.hasBytesAvailable {
            count = stream.read(&buffer, maxLength: buffer.count)
            data.append(buffer, count: max(count, 0))
        }
        copy.httpBody = data
        return copy
    }
}

/// A pause that writes down its seconds and does not wait. It can fail on the n-th pause.
final class FakePause: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: [TimeInterval] = []
    private let cancelAt: Int?

    init(cancelAtPause: Int? = nil) {
        cancelAt = cancelAtPause
    }

    var recorded: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return seconds
    }

    private func record(_ step: TimeInterval) -> Int {
        lock.lock()
        defer { lock.unlock() }
        seconds.append(step)
        return seconds.count
    }

    func wait(_ step: TimeInterval) async throws {
        let count = record(step)
        guard count != cancelAt else { throw CancellationError() }
    }
}

/// Collects the log lines the client writes.
final class LogLines: @unchecked Sendable {
    private let lock = NSLock()
    private var collected: [String] = []

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return collected
    }

    func add(_ line: String) {
        lock.lock()
        collected.append(line)
        lock.unlock()
    }
}

/// Keeps the code the client reports.
final class CodeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ConnectCode?

    var code: ConnectCode? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ code: ConnectCode) {
        lock.lock()
        stored = code
        lock.unlock()
    }
}

let connectRequestID = "req_0123456789abcdefghij_XYZ-0123456789"
let connectUserCode = "ABCD-EFGH"
let connectKeyText = "the-secret-client-key-123"

func startBody(
    requestID: String = connectRequestID,
    userCode: String = connectUserCode,
    expires: String = "600"
) -> String {
    #"{"request_id":"\#(requestID)","user_code":"\#(userCode)","expires_in_seconds":\#(expires)}"#
}

func approvedBody(key: String = connectKeyText) -> String {
    #"{"status":"approved","client_key":"\#(key)"}"#
}

let pendingBody = #"{"status":"pending"}"#
let startPath = "/api/connect/requests"
let claimPath = "/api/connect/claim"
let testDeviceID = UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0")!

/// A client that uses the fake network and the given pause. The host is the test's own.
func makeClient(host: String, pause: FakePause = FakePause(), log: LogLines = LogLines()) -> ConnectClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ConnectStubProtocol.self]
    return ConnectClient(
        baseURL: URL(string: "https://\(host)")!,
        deviceID: testDeviceID,
        session: URLSession(configuration: configuration),
        delay: pause.wait,
        log: log.add
    )
}

/// Runs one Connect and drops the code.
func runConnect(_ client: ConnectClient, name: String? = "Lab 1") async -> ConnectOutcome {
    await client.connect(name: name, onCode: { _ in })
}

/// The JSON body of a request as a dictionary.
func jsonBody(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

/// A number that one task sets and another reads.
final class IntBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ number: Int) {
        lock.lock()
        stored = number
        lock.unlock()
    }
}
