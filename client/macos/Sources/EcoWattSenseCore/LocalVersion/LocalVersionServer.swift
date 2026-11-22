// LocalVersionServer.swift: a tiny HTTP/1.1 listener on 127.0.0.1 that tells the local dashboard the app version
// (SPEC section 9, "Local version"). It is the twin of LocalVersionServer.cs of the Windows client.
// Who uses it: the app starts it at launch with `LocalVersionServer.start(version:)` and stops it at exit; the
// tests start it on a free port (port 0). The rules (what is answered, CORS) are in LocalVersionRules.swift.
// How it works: loopback only, one connection at a time (the others wait, at most 16). At most 8 KB of request
// head is read, and the whole connection (read and reply) gets 2 seconds; then the connection is closed. A busy
// port is skipped silently and counted. No timer runs while no connection is open.
import Foundation
import Network

/// A counter that many threads may read and change.
private final class SkipCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }
}

/// Answers GET /version on the loopback interface until it is stopped.
public final class LocalVersionServer: @unchecked Sendable {
    /// The most connections that wait for their turn. More are closed at once.
    private static let maxWaiting = 16
    private static let skipped = SkipCounter()

    private let listener: NWListener
    private let version: String
    private let connectionTimeout: TimeInterval
    /// Every change of the state below happens on this queue.
    private let queue = DispatchQueue(label: "uk.co.ecowattsense.local-version")

    private var startWaiter: CheckedContinuation<Bool, Never>?
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []
    private var isCancelled = false
    private var active: NWConnection?
    private var waiting: [NWConnection] = []
    private var head = Data()
    private var timeout: DispatchWorkItem?

    private init(listener: NWListener, version: String, connectionTimeout: TimeInterval) {
        self.listener = listener
        self.version = version
        self.connectionTimeout = connectionTimeout
    }

    /// How many starts were skipped because the port was busy or could not be opened. The app may log
    /// the fixed words "local_version_skipped" with this count (no address, no key).
    public static var skippedStarts: Int { skipped.value }

    /// The port the listener is bound to (useful when port 0 was asked for). 0 until it is ready.
    public var port: UInt16 { listener.port?.rawValue ?? 0 }

    /// Starts listening on 127.0.0.1 and begins to answer in the background.
    /// - Parameters:
    ///   - port: The TCP port. `LocalVersionRules.port` in the app, 0 for a free port in tests.
    ///   - version: The version text to give. A "+build" suffix is cut off.
    ///   - connectionTimeout: The seconds one connection may take. 2 in the app; tests may shorten it.
    /// - Returns: The running server, or nil when the port is busy or cannot be opened.
    public static func start(
        port: UInt16 = LocalVersionRules.port,
        version: String,
        connectionTimeout: TimeInterval = 2
    ) async -> LocalVersionServer? {
        guard let listener = makeListener(port: port) else {
            skipped.increment()
            return nil
        }
        let server = LocalVersionServer(
            listener: listener,
            version: LocalVersionRules.cleanVersion(version),
            connectionTimeout: connectionTimeout
        )
        guard await server.listen() else {
            server.stop()
            skipped.increment()
            return nil
        }
        return server
    }

    /// Makes a listener that is bound to 127.0.0.1 and to the loopback interface only, so no other computer can reach it.
    private static func makeListener(port: UInt16) -> NWListener? {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        return try? NWListener(using: parameters)
    }

    /// Stops listening and closes the open connections. It returns at once; the port is free a moment later.
    public func stop() {
        queue.async { self.shutDown() }
    }

    /// Stops listening and returns when the port is free again.
    public func stopAndWait() async {
        await withCheckedContinuation { continuation in
            queue.async { self.shutDown(waiter: continuation) }
        }
    }

    // MARK: - Listener (all on `queue`)

    /// Starts the listener and waits until it is ready or has failed.
    /// - Returns: True when it is ready (the port was free).
    private func listen() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { self.beginListening(continuation) }
        }
    }

    private func beginListening(_ continuation: CheckedContinuation<Bool, Never>) {
        startWaiter = continuation
        listener.stateUpdateHandler = { self.listenerChanged($0) }
        listener.newConnectionHandler = { self.accept($0) }
        listener.start(queue: queue)
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .ready: finishStart(true)
        case .failed: finishStart(false)
        case .cancelled: listenerCancelled()
        default: break
        }
    }

    /// Tells `start` how it went. Only the first answer counts.
    private func finishStart(_ ok: Bool) {
        guard let waiter = startWaiter else { return }
        startWaiter = nil
        waiter.resume(returning: ok)
        if !ok { listener.cancel() }
    }

    /// The listener is gone: let go of the handlers (they hold this object) and wake the ones that wait for the stop.
    private func listenerCancelled() {
        isCancelled = true
        listener.stateUpdateHandler = nil
        listener.newConnectionHandler = nil
        finishStart(false)
        let waiters = stopWaiters
        stopWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    private func shutDown(waiter: CheckedContinuation<Void, Never>? = nil) {
        if let waiter { stopWaiters.append(waiter) }
        closeAllConnections()
        if isCancelled { listenerCancelled() }
        listener.cancel()
    }

    private func closeAllConnections() {
        timeout?.cancel()
        timeout = nil
        active?.cancel()
        active = nil
        for connection in waiting { connection.cancel() }
        waiting = []
    }

    // MARK: - Connections (all on `queue`)

    /// A new connection: it waits for its turn. Too many waiting ones are closed.
    private func accept(_ connection: NWConnection) {
        guard !isCancelled, waiting.count < Self.maxWaiting else {
            connection.cancel()
            return
        }
        waiting.append(connection)
        startNextConnection()
    }

    /// Takes the first waiting connection when none is being answered.
    private func startNextConnection() {
        guard active == nil, !waiting.isEmpty else { return }
        let connection = waiting.removeFirst()
        active = connection
        head = Data()
        connection.stateUpdateHandler = { self.connectionChanged(connection, $0) }
        connection.start(queue: queue)
        startTimeout(for: connection)
        readMore(from: connection)
    }

    private func connectionChanged(_ connection: NWConnection, _ state: NWConnection.State) {
        switch state {
        case .failed, .cancelled: finish(connection)
        default: break
        }
    }

    /// The connection gets `connectionTimeout` seconds in all. A client that sends nothing is cut off.
    private func startTimeout(for connection: NWConnection) {
        let item = DispatchWorkItem { self.finish(connection) }
        timeout = item
        queue.asyncAfter(deadline: .now() + connectionTimeout, execute: item)
    }

    /// Asks for more bytes of the head. Never asks for more than the limit allows.
    private func readMore(from connection: NWConnection) {
        let room = LocalVersionRules.maxHeadBytes - head.count
        connection.receive(minimumIncompleteLength: 1, maximumLength: room) { data, _, isComplete, error in
            self.didRead(connection, data, isComplete: isComplete, error: error)
        }
    }

    private func didRead(_ connection: NWConnection, _ data: Data?, isComplete: Bool, error: NWError?) {
        guard connection === active else { return }
        head.append(data ?? Data())
        guard LocalVersionRules.headComplete(head) else {
            keepReading(connection, isComplete: isComplete, error: error)
            return
        }
        answer(connection)
    }

    /// The head is not complete yet: read on, or give up when the client left, failed or sent too much (no reply then).
    private func keepReading(_ connection: NWConnection, isComplete: Bool, error: NWError?) {
        let canRead = error == nil && !isComplete && head.count < LocalVersionRules.maxHeadBytes
        guard canRead else {
            finish(connection)
            return
        }
        readMore(from: connection)
    }

    private func answer(_ connection: NWConnection) {
        let request = LocalVersionRules.parseHead(LocalVersionRules.headText(head))
        let reply = LocalVersionRules.buildResponse(request, version: version)
        connection.send(
            content: Data(reply.utf8),
            contentContext: .finalMessage,
            isComplete: true,
            completion: .contentProcessed { _ in self.finish(connection) }
        )
    }

    /// Closes the connection and starts the next waiting one. Safe to call more than once.
    private func finish(_ connection: NWConnection) {
        guard connection === active else { return }
        timeout?.cancel()
        timeout = nil
        active = nil
        connection.cancel()
        startNextConnection()
    }
}
