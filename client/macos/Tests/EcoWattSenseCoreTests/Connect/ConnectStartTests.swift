// Tests of the first Connect call (C1): the body it sends, the answer codes and the checks of
// the answer. No network, no sleep.
import Foundation
import Testing
@testable import EcoWattSenseCore

/// One row: a name for the host, the reply of the server and what the client must say.
struct StartCase: Sendable, CustomTestStringConvertible {
    let label: String
    let reply: ConnectStubProtocol.Reply
    let expected: ConnectOutcome

    var host: String { "start-\(label).stub.test" }
    var testDescription: String { label }
}

let startStatusCases: [StartCase] = [
    StartCase(label: "404", reply: .json(404, #"{"detail":"Not Found"}"#), expected: .failed(.notSupported)),
    StartCase(label: "405", reply: .json(405, #"{"detail":"Method Not Allowed"}"#), expected: .failed(.notSupported)),
    StartCase(label: "429", reply: .json(429, #"{"detail":"Too many connect requests"}"#), expected: .failed(.tooManyRequests)),
    StartCase(label: "503", reply: .json(503, #"{"detail":"Client key is not configured"}"#), expected: .failed(.noClientKey)),
    StartCase(label: "422", reply: .json(422, #"{"detail":"bad"}"#), expected: .failed(.notAnswered)),
    StartCase(label: "401", reply: .json(401, #"{"detail":"no"}"#), expected: .failed(.notAnswered)),
    StartCase(label: "500", reply: .json(500, "{}"), expected: .failed(.notAnswered)),
    StartCase(label: "502", reply: .json(502, "{}"), expected: .failed(.notAnswered)),
    StartCase(label: "200-not-201", reply: .json(200, startBody()), expected: .failed(.notAnswered)),
    StartCase(label: "timeout", reply: .fail(.timedOut), expected: .failed(.notAnswered)),
    StartCase(label: "offline", reply: .fail(.notConnectedToInternet), expected: .failed(.notAnswered)),
    StartCase(label: "tls", reply: .fail(.serverCertificateUntrusted), expected: .failed(.notAnswered)),
    StartCase(label: "cancelled", reply: .fail(.cancelled), expected: .cancelled),
]

@Test(arguments: startStatusCases)
func everyStatusOfTheFirstCallGivesItsResult(_ row: StartCase) async {
    ConnectStubProtocol.script(host: row.host, path: startPath, [row.reply])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: row.host, pause: pause))

    #expect(outcome == row.expected)
    #expect(pause.recorded.isEmpty)
    #expect(ConnectStubProtocol.requests(host: row.host, path: claimPath).isEmpty)
}

let badStartCases: [StartCase] = [
    StartCase(label: "page", reply: .page("<html>login</html>"), expected: .failed(.notAnswered)),
    StartCase(label: "not-json", reply: .json(201, "not json at all"), expected: .failed(.notAnswered)),
    StartCase(label: "empty", reply: .json(201, ""), expected: .failed(.notAnswered)),
    StartCase(label: "array", reply: .json(201, "[]"), expected: .failed(.notAnswered)),
    StartCase(label: "no-request-id", reply: .json(201, #"{"user_code":"ABCD-EFGH","expires_in_seconds":600}"#), expected: .failed(.notAnswered)),
    StartCase(label: "no-user-code", reply: .json(201, #"{"request_id":"\#(connectRequestID)","expires_in_seconds":600}"#), expected: .failed(.notAnswered)),
    StartCase(label: "no-expires", reply: .json(201, #"{"request_id":"\#(connectRequestID)","user_code":"ABCD-EFGH"}"#), expected: .failed(.notAnswered)),
    StartCase(label: "id-number", reply: .json(201, #"{"request_id":12345678901234567890,"user_code":"ABCD-EFGH","expires_in_seconds":600}"#), expected: .failed(.notAnswered)),
    StartCase(label: "code-number", reply: .json(201, #"{"request_id":"\#(connectRequestID)","user_code":12345678,"expires_in_seconds":600}"#), expected: .failed(.notAnswered)),
    StartCase(label: "expires-text", reply: .json(201, startBody(expires: #""600""#)), expected: .failed(.notAnswered)),
    StartCase(label: "expires-bool", reply: .json(201, startBody(expires: "true")), expected: .failed(.notAnswered)),
    StartCase(label: "expires-null", reply: .json(201, startBody(expires: "null")), expected: .failed(.notAnswered)),
    StartCase(label: "expires-zero", reply: .json(201, startBody(expires: "0")), expected: .failed(.notAnswered)),
    StartCase(label: "expires-negative", reply: .json(201, startBody(expires: "-5")), expected: .failed(.notAnswered)),
    StartCase(label: "expires-3601", reply: .json(201, startBody(expires: "3601")), expected: .failed(.notAnswered)),
    StartCase(label: "expires-huge", reply: .json(201, startBody(expires: "99999999999999999999")), expected: .failed(.notAnswered)),
    StartCase(label: "expires-fraction", reply: .json(201, startBody(expires: "600.5")), expected: .failed(.notAnswered)),
    StartCase(label: "id-19", reply: .json(201, startBody(requestID: String(repeating: "a", count: 19))), expected: .failed(.notAnswered)),
    StartCase(label: "id-101", reply: .json(201, startBody(requestID: String(repeating: "a", count: 101))), expected: .failed(.notAnswered)),
    StartCase(label: "id-empty", reply: .json(201, startBody(requestID: "")), expected: .failed(.notAnswered)),
    StartCase(label: "code-no-hyphen", reply: .json(201, startBody(userCode: "ABCDEFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-short", reply: .json(201, startBody(userCode: "ABC-EFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-long", reply: .json(201, startBody(userCode: "ABCDE-FGHJ")), expected: .failed(.notAnswered)),
    StartCase(label: "code-two-hyphens", reply: .json(201, startBody(userCode: "AB-CD-EFG")), expected: .failed(.notAnswered)),
    StartCase(label: "code-zero", reply: .json(201, startBody(userCode: "ABC0-EFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-one", reply: .json(201, startBody(userCode: "ABC1-EFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-letter-O", reply: .json(201, startBody(userCode: "ABCO-EFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-letter-I", reply: .json(201, startBody(userCode: "ABCI-EFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-lowercase", reply: .json(201, startBody(userCode: "abcd-efgh")), expected: .failed(.notAnswered)),
    StartCase(label: "code-symbol", reply: .json(201, startBody(userCode: "AB&D-EFGH")), expected: .failed(.notAnswered)),
    StartCase(label: "code-hyphen-wrong-place", reply: .json(201, startBody(userCode: "ABCDE-FGH")), expected: .failed(.notAnswered)),
]

@Test(arguments: badStartCases)
func aBadAnswerOfTheFirstCallGivesTheServerDidNotAnswer(_ row: StartCase) async {
    ConnectStubProtocol.script(host: row.host, path: startPath, [row.reply])
    let box = CodeBox()
    let client = makeClient(host: row.host)

    let outcome = await client.connect(name: "Lab 1", onCode: box.set)

    #expect(outcome == row.expected)
    #expect(outcome.line == "The server did not answer.")
    #expect(box.code == nil)
    #expect(ConnectStubProtocol.requests(host: row.host, path: claimPath).isEmpty)
}

@Test func theLimitsOfAGoodStartAnswerAreAccepted() async {
    let host = "start-limits.stub.test"
    let longestID = String(repeating: "k", count: 100)
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody(requestID: longestID, userCode: "23AB-CDEF", expires: "1"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])
    let box = CodeBox()

    let outcome = await makeClient(host: host).connect(name: nil, onCode: box.set)

    #expect(outcome == .approved(ConnectKey(connectKeyText)))
    #expect(box.code?.userCode == "23AB-CDEF")
    #expect(box.code?.expiresInSeconds == 1)
    let claim = ConnectStubProtocol.requests(host: host, path: claimPath).first
    #expect(claim?.httpBody != nil)
}

@Test func theShortestIDAndTheLongestLifetimeAreAccepted() async {
    let host = "start-limits2.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody(requestID: String(repeating: "r", count: 20), expires: "3600"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])
    let box = CodeBox()

    let outcome = await makeClient(host: host).connect(name: nil, onCode: box.set)

    #expect(outcome == .approved(ConnectKey(connectKeyText)))
    #expect(box.code?.expiresInSeconds == 3600)
}

@Test func theFirstCallIsAPostWithoutAKeyAndWithTheRightBody() async throws {
    let host = "start-body.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])

    _ = await runConnect(makeClient(host: host), name: "  Lab 1 PC 03  ")

    let request = try #require(ConnectStubProtocol.requests(host: host, path: startPath).first)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "X-EWS-Key") == nil)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    let body = try jsonBody(request)
    #expect(Set(body.keys) == ["device_id", "device_name", "os", "device_type"])
    #expect(body["device_id"] as? String == "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0")
    #expect(body["device_name"] as? String == "Lab 1 PC 03")
    #expect(body["os"] as? String == "macos")
    #expect(body["device_type"] as? String == "laptop")
}

@Test func theFirstCallUsesTheSameOSAndTypeAsTheReports() async throws {
    let host = "start-same-type.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])
    let registration = DeviceRegistration(deviceName: nil)

    _ = await runConnect(makeClient(host: host))

    let body = try jsonBody(#require(ConnectStubProtocol.requests(host: host, path: startPath).first))
    #expect(body["os"] as? String == registration.os)
    #expect(body["device_type"] as? String == registration.deviceType)
}

@Test(arguments: [nil, "", "   ", "\n\t "] as [String?])
func anEmptyNameIsSentAsNull(_ name: String?) async throws {
    let host = "start-empty-\(name?.count ?? -1).stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])

    _ = await runConnect(makeClient(host: host), name: name)

    let request = try #require(ConnectStubProtocol.requests(host: host, path: startPath).first)
    let body = try jsonBody(request)
    #expect(body["device_name"] is NSNull)
    #expect(Set(body.keys).contains("device_name"))
}

@Test(arguments: [
    #"The "Lab" PC"#,
    "It's a 'quoted' name",
    #"back\slash and /slash"#,
    "Zażółć gęślą jaźń",
    "Café 日本語 🙂",
    #"{"json":"inside"}"#,
])
func aNameWithQuotesOrNonASCIICharactersIsSentIntact(_ name: String) async throws {
    let host = "start-name-\(abs(name.hashValue)).stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])

    _ = await runConnect(makeClient(host: host), name: name)

    let request = try #require(ConnectStubProtocol.requests(host: host, path: startPath).first)
    let body = try jsonBody(request)
    #expect(body["device_name"] as? String == name)
}

@Test func aLongNameIsCutToSixtyAndLineBreaksAreDropped() async throws {
    let host = "start-longname.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])

    _ = await runConnect(makeClient(host: host), name: "A\nB" + String(repeating: "x", count: 100))

    let request = try #require(ConnectStubProtocol.requests(host: host, path: startPath).first)
    let sent = try #require(jsonBody(request)["device_name"] as? String)
    #expect(sent.count == 60)
    #expect(sent.hasPrefix("ABx"))
}

@Test func theFirstCallGoesToTheAddressPathOfTheServer() async throws {
    let host = "start-prefix.stub.test"
    ConnectStubProtocol.script(host: host, path: "/ews" + startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: "/ews" + claimPath, [.json(approvedBody())])
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ConnectStubProtocol.self]
    let client = try #require(ConnectClient(address: "https://\(host)/ews/", deviceID: testDeviceID, session: URLSession(configuration: configuration), delay: FakePause().wait))

    let outcome = await runConnect(client)

    #expect(outcome == .approved(ConnectKey(connectKeyText)))
    #expect(ConnectStubProtocol.requests(host: host, path: "/ews" + startPath).count == 1)
}

@Test func theAddressRulesOfTheReportClientApply() {
    #expect(ConnectClient(address: "http://example.com", deviceID: testDeviceID) == nil)
    #expect(ConnectClient(address: "", deviceID: testDeviceID) == nil)
    #expect(ConnectClient(address: "ftp://example.com", deviceID: testDeviceID) == nil)
    #expect(ConnectClient(address: "example.com", deviceID: testDeviceID) != nil)
    #expect(ConnectClient(address: "http://localhost:8000", deviceID: testDeviceID) != nil)
    #expect(ConnectClient(address: "http://lab-server.local", deviceID: testDeviceID) != nil)
}
