// Tests of the wait (C4): the answer codes, the checks of the answers, the wait schedule, the
// end of the lifetime and the cancel. No network, no sleep.
import Foundation
import Testing
@testable import EcoWattSenseCore

/// One row for the claim call.
struct ClaimCase: Sendable, CustomTestStringConvertible {
    let label: String
    let reply: ConnectStubProtocol.Reply
    let expected: ConnectOutcome

    var host: String { "claim-\(label).stub.test" }
    var testDescription: String { label }
}

let claimStatusCases: [ClaimCase] = [
    ClaimCase(label: "404", reply: .json(404, #"{"detail":"Connect request not found"}"#), expected: .failed(.expired)),
    ClaimCase(label: "429", reply: .json(429, "{}"), expected: .failed(.notAnswered)),
    ClaimCase(label: "503", reply: .json(503, "{}"), expected: .failed(.notAnswered)),
    ClaimCase(label: "500", reply: .json(500, "{}"), expected: .failed(.notAnswered)),
    ClaimCase(label: "422", reply: .json(422, "{}"), expected: .failed(.notAnswered)),
    ClaimCase(label: "401", reply: .json(401, "{}"), expected: .failed(.notAnswered)),
    ClaimCase(label: "405", reply: .json(405, "{}"), expected: .failed(.notAnswered)),
    ClaimCase(label: "201", reply: .json(201, approvedBody()), expected: .failed(.notAnswered)),
    ClaimCase(label: "timeout", reply: .fail(.timedOut), expected: .failed(.notAnswered)),
    ClaimCase(label: "dropped", reply: .fail(.networkConnectionLost), expected: .failed(.notAnswered)),
    ClaimCase(label: "offline", reply: .fail(.notConnectedToInternet), expected: .failed(.notAnswered)),
    ClaimCase(label: "cancelled", reply: .fail(.cancelled), expected: .cancelled),
    ClaimCase(label: "approved", reply: .json(approvedBody()), expected: .approved(ConnectKey(connectKeyText))),
]

@Test(arguments: claimStatusCases)
func everyStatusOfTheClaimCallGivesItsResult(_ row: ClaimCase) async {
    ConnectStubProtocol.script(host: row.host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: row.host, path: claimPath, [row.reply])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: row.host, pause: pause))

    #expect(outcome == row.expected)
    #expect(pause.recorded == [2])
    #expect(ConnectStubProtocol.requests(host: row.host, path: claimPath).count == 1)
}

let longKey = String(repeating: "k", count: 200)
let tooLongKey = String(repeating: "k", count: 201)

let badClaimCases: [ClaimCase] = [
    ClaimCase(label: "page", reply: .page("<html>login</html>"), expected: .failed(.notAnswered)),
    ClaimCase(label: "not-json", reply: .json(200, "nope"), expected: .failed(.notAnswered)),
    ClaimCase(label: "empty", reply: .json(200, ""), expected: .failed(.notAnswered)),
    ClaimCase(label: "array", reply: .json(200, "[]"), expected: .failed(.notAnswered)),
    ClaimCase(label: "no-status", reply: .json(200, #"{"client_key":"abc"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "status-number", reply: .json(200, #"{"status":1}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "status-unknown", reply: .json(200, #"{"status":"done"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "status-case", reply: .json(200, #"{"status":"Approved","client_key":"abc"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "approved-no-key", reply: .json(200, #"{"status":"approved"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "approved-null-key", reply: .json(200, #"{"status":"approved","client_key":null}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "approved-number-key", reply: .json(200, #"{"status":"approved","client_key":123}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "approved-object-key", reply: .json(200, #"{"status":"approved","client_key":{"a":1}}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "empty-key", reply: .json(200, approvedBody(key: "")), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-newline", reply: .json(200, #"{"status":"approved","client_key":"abc\ndef"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-return", reply: .json(200, #"{"status":"approved","client_key":"abc\rdef"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-tab", reply: .json(200, #"{"status":"approved","client_key":"abc\tdef"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-nul", reply: .json(200, #"{"status":"approved","client_key":"abc\u0000def"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-delete", reply: .json(200, #"{"status":"approved","client_key":"abc\u007fdef"}"#), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-too-long", reply: .json(200, approvedBody(key: tooLongKey)), expected: .failed(.notAnswered)),
    ClaimCase(label: "key-200", reply: .json(200, approvedBody(key: longKey)), expected: .approved(ConnectKey(longKey))),
    ClaimCase(label: "key-1", reply: .json(200, approvedBody(key: "k")), expected: .approved(ConnectKey("k"))),
    ClaimCase(label: "key-unicode", reply: .json(200, approvedBody(key: "Zażółć-日本")), expected: .approved(ConnectKey("Zażółć-日本"))),
    ClaimCase(label: "pending-extra-fields", reply: .json(200, #"{"status":"pending","extra":[1,2]}"#), expected: .failed(.expired)),
]

@Test(arguments: badClaimCases)
func theAnswersOfTheClaimCallAreChecked(_ row: ClaimCase) async {
    ConnectStubProtocol.script(host: row.host, path: startPath, [.json(201, startBody(expires: "2"))])
    ConnectStubProtocol.script(host: row.host, path: claimPath, [row.reply])

    let outcome = await runConnect(makeClient(host: row.host))

    #expect(outcome == row.expected)
}

@Test func theClaimCallSendsOnlyTheRequestIDInTheBodyAndNotInTheAddress() async throws {
    let host = "claim-body.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])

    _ = await runConnect(makeClient(host: host))

    let request = try #require(ConnectStubProtocol.requests(host: host, path: claimPath).first)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "X-EWS-Key") == nil)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try jsonBody(request)
    #expect(Set(body.keys) == ["request_id"])
    #expect(body["request_id"] as? String == connectRequestID)
    #expect(request.url?.query == nil)
    #expect(request.url?.absoluteString.contains(connectRequestID) == false)
    let all = ConnectStubProtocol.requests(host: host).compactMap { $0.url?.absoluteString }
    #expect(all.allSatisfy { !$0.contains(connectRequestID) && !$0.contains(connectUserCode) })
}

@Test func pendingAnswersKeepTheWaitGoingUntilApproved() async {
    let host = "wait-pending.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody), .json(pendingBody), .json(pendingBody), .json(approvedBody())])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    #expect(outcome == .approved(ConnectKey(connectKeyText)))
    #expect(pause.recorded == [2, 2, 2, 2])
    #expect(ConnectStubProtocol.requests(host: host, path: claimPath).count == 4)
}

@Test func theCodeIsReportedBeforeTheWaitStarts() async {
    let host = "wait-code-first.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])
    let pause = FakePause()
    let box = CodeBox()
    let pausesAtCode = IntBox()
    let client = makeClient(host: host, pause: pause)

    _ = await client.connect(name: "Lab", onCode: { code in
        box.set(code)
        pausesAtCode.set(pause.recorded.count)
    })

    #expect(pausesAtCode.value == 0)
    #expect(box.code?.userCode == connectUserCode)
    #expect(box.code?.pageURL.absoluteString == "https://\(host)/connect?code=ABCD-EFGH")
    #expect(box.code?.typeURL.absoluteString == "https://\(host)/connect")
    #expect(box.code?.expiresInSeconds == 600)
}

@Test func theWaitAsksEveryTwoSecondsFor30SecondsThenEveryFive() async {
    let host = "wait-schedule.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody(expires: "600"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody)])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    let steps = pause.recorded
    #expect(outcome == .failed(.expired))
    #expect(steps.prefix(15).allSatisfy { $0 == 2 })
    #expect(steps.dropFirst(15).allSatisfy { $0 == 5 })
    #expect(steps.count == 15 + 114)
    #expect(steps.reduce(0, +) == 600)
    #expect(ConnectStubProtocol.requests(host: host, path: claimPath).count == steps.count)
}

@Test func theWaitStopsWhenTheLifetimeIsOver() async {
    let host = "wait-lifetime.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody(expires: "40"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody)])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    #expect(outcome == .failed(.expired))
    #expect(outcome.line == "The code has expired. Click Connect again.")
    #expect(pause.recorded == Array(repeating: 2, count: 15) + [5, 5])
}

@Test func aLifetimeOfOneSecondAsksOnceAndStops() async {
    let host = "wait-lifetime1.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody(expires: "1"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody)])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    #expect(outcome == .failed(.expired))
    #expect(pause.recorded == [2])
    #expect(ConnectStubProtocol.requests(host: host, path: claimPath).count == 1)
}

@Test func aNotFoundInTheMiddleOfTheWaitStopsAtOnce() async {
    let host = "wait-404.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody), .json(404, #"{"detail":"x"}"#)])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    #expect(outcome == .failed(.expired))
    #expect(pause.recorded == [2, 2])
}

@Test func aNetworkThatDropsInTheMiddleOfTheWaitEndsWithTheServerDidNotAnswer() async {
    let host = "wait-drop.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody), .json(pendingBody), .fail(.networkConnectionLost), .json(approvedBody())])
    let pause = FakePause()

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    #expect(outcome == .failed(.notAnswered))
    #expect(pause.recorded == [2, 2, 2])
    #expect(ConnectStubProtocol.requests(host: host, path: claimPath).count == 3)
}

@Test func aCancelInThePauseGivesCancelledAndAsksNoMore() async {
    let host = "wait-cancel-pause.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody)])
    let pause = FakePause(cancelAtPause: 3)

    let outcome = await runConnect(makeClient(host: host, pause: pause))

    #expect(outcome == .cancelled)
    #expect(outcome.line == nil)
    #expect(pause.recorded == [2, 2, 2])
    #expect(ConnectStubProtocol.requests(host: host, path: claimPath).count == 2)
}

@Test func cancellingTheTaskWhileItWaitsGivesCancelled() async {
    let host = "wait-cancel-task.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(pendingBody)])
    let (signals, signal) = AsyncStream<Void>.makeStream()
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ConnectStubProtocol.self]
    let client = ConnectClient(
        baseURL: URL(string: "https://\(host)")!,
        deviceID: testDeviceID,
        session: URLSession(configuration: configuration),
        delay: ConnectClient.sleep
    )
    let task = Task {
        let outcome = await client.connect(name: "Lab", onCode: { _ in signal.yield() })
        signal.finish()
        return outcome
    }
    var iterator = signals.makeAsyncIterator()
    _ = await iterator.next()

    task.cancel()
    let outcome = await task.value

    #expect(outcome == .cancelled)
    #expect(ConnectStubProtocol.requests(host: host, path: claimPath).isEmpty)
}

@Test func aTaskCancelledBeforeItStartsDoesNotCallTheServer() async {
    let host = "wait-cancel-early.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody())])
    let client = makeClient(host: host)
    let task = Task {
        await Task.yield()
        return await runConnect(client)
    }
    task.cancel()

    let outcome = await task.value

    #expect(outcome == .cancelled)
    #expect(ConnectStubProtocol.requests(host: host).isEmpty)
}

@Test func connectCalledTwiceMakesTwoIndependentRequests() async {
    let host = "wait-twice.stub.test"
    ConnectStubProtocol.script(host: host, path: startPath, [.json(201, startBody()), .json(201, startBody(requestID: "second-request-id-0123456789", userCode: "WXYZ-2345"))])
    ConnectStubProtocol.script(host: host, path: claimPath, [.json(approvedBody())])
    let client = makeClient(host: host)
    let first = CodeBox()
    let second = CodeBox()

    let one = await client.connect(name: "A", onCode: first.set)
    let two = await client.connect(name: "A", onCode: second.set)

    #expect(one == .approved(ConnectKey(connectKeyText)))
    #expect(two == .approved(ConnectKey(connectKeyText)))
    #expect(first.code?.userCode == "ABCD-EFGH")
    #expect(second.code?.userCode == "WXYZ-2345")
    let ids = ConnectStubProtocol.requests(host: host, path: claimPath).compactMap { try? jsonBody($0)["request_id"] as? String }
    #expect(ids == [connectRequestID, "second-request-id-0123456789"])
}

@Test func theScheduleIsTwoSecondsForThirtySecondsThenFive() {
    var schedule = ConnectSchedule(lifetime: 600)
    var steps: [TimeInterval] = []
    while let step = schedule.next() {
        steps.append(step)
    }

    #expect(steps.count == 129)
    #expect(steps.prefix(15).allSatisfy { $0 == 2 })
    #expect(steps.dropFirst(15).allSatisfy { $0 == 5 })
    #expect(schedule.elapsed == 600)
    #expect(schedule.next() == nil)
}

@Test func theScheduleEndsAtOrAfterTheLifetimeAndNeverBefore() {
    var schedule = ConnectSchedule(lifetime: 31)
    var steps: [TimeInterval] = []
    while let step = schedule.next() {
        steps.append(step)
    }

    #expect(steps == Array(repeating: 2, count: 15) + [5])
}
