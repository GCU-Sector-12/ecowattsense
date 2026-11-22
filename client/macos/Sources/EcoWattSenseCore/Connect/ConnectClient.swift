// The Connect client: asks the server for a client key and waits until the admin approves this
// Mac in the dashboard (contract: "Connect a computer without typing the server key").
// Used by the Settings window. This file has no window code and no Keychain call: the key is
// given back to the caller and nothing here keeps it.
import Foundation

/// Waits for a pause. The real one sleeps; tests use one that only writes down the seconds.
public typealias ConnectDelay = @Sendable (TimeInterval) async throws -> Void

/// Talks to the two Connect endpoints. It holds no state, so one value can start many Connects.
/// Each call to `connect` is its own request on the server.
public struct ConnectClient: Sendable {
    private let baseURL: URL
    private let deviceID: UUID
    private let session: URLSession
    private let delay: ConnectDelay
    private let log: @Sendable (String) -> Void

    /// - Parameters:
    ///   - baseURL: the server address as `ServerAddress.parse` gives it.
    ///   - deviceID: the id of this Mac (`ClientFiles.deviceID()`).
    ///   - session: the network session. The default is the one the report client uses.
    ///   - delay: the pause between two asks. Tests give one that does not wait.
    ///   - log: gets fixed words only: `connect_start` and `connect_result <word>`.
    public init(
        baseURL: URL,
        deviceID: UUID,
        session: URLSession = HTTPServerAPI.makeSession(),
        delay: @escaping ConnectDelay = ConnectClient.sleep,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.baseURL = baseURL
        self.deviceID = deviceID
        self.session = session
        self.delay = delay
        self.log = log
    }

    /// The same, from the address text of the Settings window. nil when the address is not allowed
    /// (`ServerAddress.parse`: https, or http only for this Mac and the local network).
    public init?(
        address: String,
        deviceID: UUID,
        session: URLSession = HTTPServerAPI.makeSession(),
        delay: @escaping ConnectDelay = ConnectClient.sleep,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        guard let baseURL = ServerAddress.parse(address) else { return nil }
        self.init(baseURL: baseURL, deviceID: deviceID, session: session, delay: delay, log: log)
    }

    /// The real pause. It stops at once when the task is cancelled.
    public static func sleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }

    /// Asks for a code, reports it through `onCode`, then waits for the admin until the answer is
    /// approved, a 404, the lifetime is over, a call fails or the task is cancelled.
    /// - Parameters:
    ///   - name: the name of this Mac. Trimmed; nothing left is sent as null.
    ///   - onCode: called once, as soon as the server gave the code. Show it and open the page.
    /// - Returns: how it ended. The key is only in `.approved`; it is never logged or kept.
    public func connect(name: String?, onCode: @Sendable (ConnectCode) -> Void) async -> ConnectOutcome {
        log("connect_start")
        let outcome = await run(name: name, onCode: onCode)
        log("connect_result \(outcome.word)")
        return outcome
    }

    private func run(name: String?, onCode: @Sendable (ConnectCode) -> Void) async -> ConnectOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let started = await start(name: name)
        switch started {
        case .failure(let stop): return stop.outcome
        case .success(let answer): return await report(answer, onCode: onCode)
        }
    }

    /// Gives the code to the window and starts the wait.
    private func report(_ answer: ConnectStartAnswer, onCode: @Sendable (ConnectCode) -> Void) async -> ConnectOutcome {
        guard let code = makeCode(answer) else { return .failed(.notAnswered) }
        onCode(code)
        return await wait(requestID: answer.requestID, lifetime: TimeInterval(answer.expiresInSeconds))
    }

    private func makeCode(_ answer: ConnectStartAnswer) -> ConnectCode? {
        guard let page = ConnectCode.pageURL(address: baseURL, code: answer.userCode) else { return nil }
        guard let plain = ConnectCode.pageURL(address: baseURL, code: nil) else { return nil }
        return ConnectCode(userCode: answer.userCode, pageURL: page, typeURL: plain, expiresInSeconds: answer.expiresInSeconds)
    }

    // MARK: First call (C1)

    private func start(name: String?) async -> Result<ConnectStartAnswer, ConnectStop> {
        let body = ConnectStartBody(deviceID: deviceID, deviceName: DeviceName.clean(name))
        guard let data = try? Wire.encoder().encode(body) else { return .failure(.failed(.notAnswered)) }
        let reply = await post(path: "api/connect/requests", body: data)
        return reply.flatMap(Self.startResult)
    }

    /// 201 is the answer. 404 and 405 are an old server. 429 and 503 have their own lines.
    private static func startResult(_ reply: ConnectReply) -> Result<ConnectStartAnswer, ConnectStop> {
        switch reply.status {
        case 201: return parsedStart(reply)
        case 404, 405: return .failure(.failed(.notSupported))
        case 429: return .failure(.failed(.tooManyRequests))
        case 503: return .failure(.failed(.noClientKey))
        default: return .failure(.failed(.notAnswered))
        }
    }

    private static func parsedStart(_ reply: ConnectReply) -> Result<ConnectStartAnswer, ConnectStop> {
        guard let data = reply.json, let answer = ConnectAnswers.start(from: data) else {
            return .failure(.failed(.notAnswered))
        }
        return .success(answer)
    }

    // MARK: The wait (C4)

    /// One loop: a round gives nil while the admin has not decided, and the loop goes on.
    private func wait(requestID: String, lifetime: TimeInterval) async -> ConnectOutcome {
        var schedule = ConnectSchedule(lifetime: lifetime)
        var outcome: ConnectOutcome?
        while outcome == nil {
            outcome = await round(requestID: requestID, schedule: &schedule)
        }
        return outcome ?? .failed(.expired)
    }

    /// One pause and one ask. nil means "still pending".
    private func round(requestID: String, schedule: inout ConnectSchedule) async -> ConnectOutcome? {
        guard let step = schedule.next() else { return .failed(.expired) }
        guard await pause(step) else { return .cancelled }
        return await claimOnce(requestID: requestID)
    }

    /// False when the pause was cancelled (or failed).
    private func pause(_ seconds: TimeInterval) async -> Bool {
        do {
            _ = try await delay(seconds)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    private func claimOnce(requestID: String) async -> ConnectOutcome? {
        guard let body = try? Wire.encoder().encode(ConnectClaimBody(requestID: requestID)) else {
            return .failed(.notAnswered)
        }
        let reply = await post(path: "api/connect/claim", body: body)
        switch reply {
        case .failure(let stop): return stop.outcome
        case .success(let answer): return Self.claimOutcome(answer)
        }
    }

    /// 200 is an answer to check. 404 is a gone request. Everything else is no answer.
    private static func claimOutcome(_ reply: ConnectReply) -> ConnectOutcome? {
        switch reply.status {
        case 200: return parsedClaim(reply)
        case 404: return .failed(.expired)
        default: return .failed(.notAnswered)
        }
    }

    private static func parsedClaim(_ reply: ConnectReply) -> ConnectOutcome? {
        guard let data = reply.json, let answer = ConnectAnswers.claim(from: data) else {
            return .failed(.notAnswered)
        }
        return answer.outcome
    }

    // MARK: Network

    /// A POST with a JSON body and no key. A cancel gives `.cancelled`; any other failure gives
    /// "The server did not answer.".
    private func post(path: String, body: Data) async -> Result<ConnectReply, ConnectStop> {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (data, response) = try await session.data(for: request)
            return Self.reply(response, data)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let failure as URLError where failure.code == .cancelled {
            return .failure(.cancelled)
        } catch {
            return .failure(.failed(.notAnswered))
        }
    }

    private static func reply(_ response: URLResponse, _ data: Data) -> Result<ConnectReply, ConnectStop> {
        guard let http = response as? HTTPURLResponse, data.count <= ConnectReply.maxBodyBytes else {
            return .failure(.failed(.notAnswered))
        }
        let type = http.value(forHTTPHeaderField: "Content-Type")
        return .success(ConnectReply(status: http.statusCode, contentType: type, body: data))
    }
}
