import Foundation
import Testing
@testable import EcoWattSenseCore

/// Answers requests without a network. Each test uses its own host name, so tests that run
/// at the same time do not meet each other's answers.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub {
        let status: Int
        let headers: [String: String]
        let body: Data
        let failure: URLError?
    }

    nonisolated(unsafe) private static var stubs: [String: Stub] = [:]
    nonisolated(unsafe) private static var seen: [String: [URLRequest]] = [:]
    private static let lock = NSLock()

    static func answer(host: String, _ stub: Stub) {
        lock.lock()
        defer { lock.unlock() }
        stubs[host] = stub
    }

    static func requests(host: String) -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen[host] ?? []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        Self.lock.lock()
        let stub = Self.stubs[host]
        Self.seen[host, default: []].append(Self.withBody(request))
        Self.lock.unlock()
        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if let failure = stub.failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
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
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        copy.httpBody = data
        return copy
    }
}

private func api(host: String, key: String = "test-key") -> HTTPServerAPI {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return HTTPServerAPI(baseURL: URL(string: "https://\(host)")!, key: key, session: URLSession(configuration: configuration))
}

private func stub(host: String, status: Int = 200, type: String? = "application/json", headers: [String: String] = [:], body: String = "{}") {
    var all = headers
    if let type { all["Content-Type"] = type }
    StubURLProtocol.answer(host: host, .init(status: status, headers: all, body: Data(body.utf8), failure: nil))
}

private func fixtureText(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/contract"))
    return try String(contentsOf: url, encoding: .utf8)
}

@Test func settingsAreAskedWithTheKeyInTheHeader() async throws {
    let host = "settings.stub.test"
    stub(host: host, body: try fixtureText("settings-response"))

    let settings = try await api(host: host, key: "secret-key").fetchSettings()

    let request = try #require(StubURLProtocol.requests(host: host).first)
    #expect(request.httpMethod == "GET")
    #expect(request.url?.path == "/api/settings")
    #expect(request.value(forHTTPHeaderField: "X-EWS-Key") == "secret-key")
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    #expect(settings.settingsVersion == 8)
}

@Test func reportsAreSentAsAJSONList() async throws {
    let host = "reports.stub.test"
    stub(host: host, body: #"{"results":[{"index":0,"status":"created","error":null},{"index":1,"status":"duplicate","error":null}]}"#)

    let results = try await api(host: host).send([makeReport(1), makeReport(2)])

    let request = try #require(StubURLProtocol.requests(host: host).first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path == "/api/reports")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let requestBody = try #require(request.httpBody)
    let sent = try #require(JSONSerialization.jsonObject(with: requestBody) as? [[String: Any]])
    #expect(sent.count == 2)
    #expect(sent[0]["state"] as? Int == 2)
    #expect(results.map(\.status) == [.created, .duplicate])
}

@Test func aPingCarriesTheAnswersToCommands() async throws {
    let host = "ping.stub.test"
    stub(host: host, body: try fixtureText("ping-response"))
    let request = PingRequest(deviceID: makeReport(0).deviceID, unsentReports: 3, acks: [CommandAck(commandID: 41, result: .done)])

    let answer = try await api(host: host).ping(request)

    let sent = try #require(StubURLProtocol.requests(host: host).first)
    #expect(sent.url?.path == "/api/ping")
    let sentBody = try #require(sent.httpBody)
    let body = try #require(JSONSerialization.jsonObject(with: sentBody) as? [String: Any])
    #expect(body["unsent_reports"] as? Int == 3)
    #expect(answer.commands.count == 2)
}

@Test func aLoginPageWithStatus200IsNotOurServer() async {
    let host = "portal.stub.test"
    stub(host: host, type: "text/html", body: "<html>Wi-Fi login</html>")

    await #expect(throws: ServerError.notOurServer) { try await api(host: host).send([makeReport(1)]) }
}

@Test func jsonThatIsNotWhatWeExpectIsNotOurServer() async {
    let host = "other.stub.test"
    stub(host: host, body: #"{"hello":"world"}"#)

    await #expect(throws: ServerError.notOurServer) { try await api(host: host).fetchSettings() }
}

@Test func maintenanceAsksUsToWait() async {
    let host = "maintenance.stub.test"
    stub(host: host, status: 503, headers: ["Retry-After": "30"], body: #"{"status":"maintenance"}"#)

    await #expect(throws: ServerError.maintenance(retryAfter: 30)) { try await api(host: host).fetchSettings() }
}

@Test func aWrongKeyIsReported() async {
    let host = "key.stub.test"
    stub(host: host, status: 401, body: #"{"detail":"Missing or wrong client key"}"#)

    await #expect(throws: ServerError.wrongKey) { try await api(host: host).fetchSettings() }
}

@Test func aNetworkFailureBecomesAServerError() async {
    let offline = "offline.stub.test"
    let tls = "tls.stub.test"
    StubURLProtocol.answer(host: offline, .init(status: 0, headers: [:], body: Data(), failure: URLError(.notConnectedToInternet)))
    StubURLProtocol.answer(host: tls, .init(status: 0, headers: [:], body: Data(), failure: URLError(.serverCertificateUntrusted)))

    await #expect(throws: ServerError.noNetwork) { try await api(host: offline).fetchSettings() }
    await #expect(throws: ServerError.secureConnectionFailed) { try await api(host: tls).fetchSettings() }
}

@Test func theSessionFailsFastInsteadOfWaitingForTheNetwork() {
    let configuration = HTTPServerAPI.makeSession().configuration

    #expect(configuration.waitsForConnectivity == false)
    #expect(configuration.timeoutIntervalForRequest == 15)
    #expect(configuration.urlCache == nil)
}

@Test func aServerOnThisMacIsLocal() {
    let local = HTTPServerAPI(baseURL: URL(string: "http://127.0.0.1:8000")!, key: "k")
    let remote = HTTPServerAPI(baseURL: URL(string: "https://ews.example.com")!, key: "k")

    #expect(local.isLocal)
    #expect(!remote.isLocal)
}

@Test func aRegistrationIsSentWithPUTToThePathOfTheComputer() async throws {
    let host = "device.stub.test"
    stub(host: host, body: try fixtureText("device-answer"))
    let id = makeReport(0).deviceID

    let answer = try await api(host: host, key: "secret-key").registerDevice(id, DeviceRegistration(deviceName: "Lab 1 PC 03"))

    let request = try #require(StubURLProtocol.requests(host: host).first)
    #expect(request.httpMethod == "PUT")
    #expect(request.url?.path == "/api/devices/5f0c1e7a-3b9d-4c1e-8a52-0d6e4f7b9a11")
    #expect(request.value(forHTTPHeaderField: "X-EWS-Key") == "secret-key")
    let requestBody = try #require(request.httpBody)
    let body = try #require(JSONSerialization.jsonObject(with: requestBody) as? [String: Any])
    #expect(body["device_name"] as? String == "Lab 1 PC 03")
    #expect(answer.created)
}

@Test func aRefusedNameIsReportedAsRefused() async {
    let host = "device-refused.stub.test"
    stub(host: host, status: 422, body: #"{"detail":"bad"}"#)

    await #expect(throws: ServerError.rejected) {
        try await api(host: host).registerDevice(makeReport(0).deviceID, DeviceRegistration(deviceName: "x"))
    }
}
