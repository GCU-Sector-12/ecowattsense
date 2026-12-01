// Tests of the result lines, the page address and the rule that the code, the request id and
// the key never reach a log line or a printed value. No network, no sleep.
import Foundation
import Testing
@testable import EcoWattSenseCore

@Test func everyResultHasItsFixedLine() {
    #expect(ConnectOutcome.approved(ConnectKey("k")).line == "Connected.")
    #expect(ConnectOutcome.failed(.notAnswered).line == "The server did not answer.")
    #expect(ConnectOutcome.failed(.notSupported).line == "This server does not support Connect. Type the key.")
    #expect(ConnectOutcome.failed(.tooManyRequests).line == "Too many requests. Try again in a few minutes.")
    #expect(ConnectOutcome.failed(.noClientKey).line == "The server has no client key set.")
    #expect(ConnectOutcome.failed(.expired).line == "The code has expired. Click Connect again.")
    #expect(ConnectOutcome.cancelled.line == nil)
}

@Test func noLineSaysSetup() {
    let failures: [ConnectFailure] = [.notAnswered, .notSupported, .tooManyRequests, .noClientKey, .expired]
    let lines = failures.map(\.line) + ["Connected."]
    #expect(lines.allSatisfy { !$0.contains("Setup") })
}

@Test func theLogWordsAreFixed() {
    #expect(ConnectOutcome.approved(ConnectKey("k")).word == "approved")
    #expect(ConnectOutcome.cancelled.word == "cancelled")
    #expect(ConnectOutcome.failed(.notAnswered).word == "not_answered")
    #expect(ConnectOutcome.failed(.notSupported).word == "not_supported")
    #expect(ConnectOutcome.failed(.tooManyRequests).word == "too_many_requests")
    #expect(ConnectOutcome.failed(.noClientKey).word == "no_client_key")
    #expect(ConnectOutcome.failed(.expired).word == "expired")
}

private let base = URL(string: "https://example.test")!

@Test func thePageAddressHoldsTheCode() {
    let url = ConnectCode.pageURL(address: base, code: "ABCD-EFGH")
    #expect(url?.absoluteString == "https://example.test/connect?code=ABCD-EFGH")
}

@Test func thePageAddressWithoutACodeIsThePlainPage() {
    #expect(ConnectCode.pageURL(address: base, code: nil)?.absoluteString == "https://example.test/connect")
}

@Test func thePageAddressKeepsThePathAndPortOfTheServer() throws {
    let address = try #require(ServerAddress.parse("http://localhost:8000/ews/"))
    let url = ConnectCode.pageURL(address: address, code: "ABCD-EFGH")
    #expect(url?.absoluteString == "http://localhost:8000/ews/connect?code=ABCD-EFGH")
}

@Test func theCodeInThePageAddressIsPercentEncoded() throws {
    let url = try #require(ConnectCode.pageURL(address: base, code: "a b&c=d#e%f+é/?"))
    #expect(url.absoluteString == "https://example.test/connect?code=a%20b%26c%3Dd%23e%25f%2B%C3%A9%2F%3F")
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    #expect(items?.count == 1)
    #expect(items?.first?.value == "a b&c=d#e%f+é/?")
}

@Test func theStartedCodeUsesTheServerAddressRules() async throws {
    let host = "result-address.stub.test"
    ConnectStubProtocol.script(host: host, path: "/ews" + startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: "/ews" + claimPath, [.json(approvedBody())])
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ConnectStubProtocol.self]
    let client = try #require(ConnectClient(address: " \(host)/ews/ ", deviceID: testDeviceID, session: URLSession(configuration: configuration), delay: FakePause().wait))
    let box = CodeBox()

    _ = await client.connect(name: nil, onCode: box.set)

    #expect(box.code?.pageURL.absoluteString == "https://\(host)/ews/connect?code=ABCD-EFGH")
    #expect(box.code?.typeURL.absoluteString == "https://\(host)/ews/connect")
}

/// Text that must never show a secret.
private func printed(_ value: Any) -> String {
    var dumped = ""
    dump(value, to: &dumped)
    return "\(value)|\(String(reflecting: value))|\(String(describing: value))|\(dumped)"
}

private let secrets = [connectRequestID, connectUserCode, connectKeyText, "ABCDEFGH"]

@Test func theLogHoldsOnlyFixedWordsOnSuccess() async {
    let host = "result-log-ok.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody), .json(approvedBody())])
    let log = LogLines()

    let outcome = await runConnect(makeClient(host: host, log: log))

    #expect(outcome == .approved(ConnectKey(connectKeyText)))
    #expect(log.lines == ["connect_start", "connect_result approved"])
}

@Test(arguments: [
    ("result-log-a.stub.test", ConnectStubProtocol.Reply.json(404, "{}"), "connect_result not_supported"),
    ("result-log-b.stub.test", ConnectStubProtocol.Reply.json(429, "{}"), "connect_result too_many_requests"),
    ("result-log-c.stub.test", ConnectStubProtocol.Reply.json(503, "{}"), "connect_result no_client_key"),
    ("result-log-d.stub.test", ConnectStubProtocol.Reply.fail(.timedOut), "connect_result not_answered"),
    ("result-log-e.stub.test", ConnectStubProtocol.Reply.fail(.cancelled), "connect_result cancelled"),
])
func theLogHoldsOnlyFixedWordsOnFailure(_ host: String, _ reply: ConnectStubProtocol.Reply, _ expected: String) async {
    ConnectStubProtocol.script(host: host, path: startPath, [reply])
    let log = LogLines()

    _ = await runConnect(makeClient(host: host, log: log))

    #expect(log.lines == ["connect_start", expected])
}

@Test func theLogAfterAWaitThatEndsHoldsNoSecret() async {
    let host = "result-log-wait.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody(expires: "10"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody)])
    let log = LogLines()

    _ = await runConnect(makeClient(host: host, log: log))

    #expect(log.lines == ["connect_start", "connect_result expired"])
    #expect(log.lines.allSatisfy { line in secrets.allSatisfy { !line.contains($0) } })
}

@Test func noPrintedResultShowsTheKeyTheCodeOrTheRequestID() async {
    let host = "result-print.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])
    let box = CodeBox()

    let outcome = await makeClient(host: host).connect(name: "Lab", onCode: box.set)

    let texts = [printed(outcome), printed(box.code as Any), printed(ConnectKey(connectKeyText))]
    #expect(texts.allSatisfy { text in !text.isEmpty && secrets.allSatisfy { !text.contains($0) } })
}

@Test func noPrintedFailureShowsASecretEither() {
    let outcomes: [ConnectOutcome] = [
        .failed(.notAnswered), .failed(.notSupported), .failed(.tooManyRequests),
        .failed(.noClientKey), .failed(.expired), .cancelled,
    ]
    let texts = outcomes.map { printed($0) }
    #expect(texts.allSatisfy { text in secrets.allSatisfy { !text.contains($0) } })
}

@Test func theKeyIsGivenBackAndTheClientKeepsNothing() async {
    let host = "result-keep.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody()), .json(404, "{}")])
    let client = makeClient(host: host)

    let first = await runConnect(client)
    let again = await runConnect(client)

    #expect(first == .approved(ConnectKey(connectKeyText)))
    if case .approved(let key) = first {
        #expect(key.value == connectKeyText)
    }
    #expect(again == .failed(.expired))
}
