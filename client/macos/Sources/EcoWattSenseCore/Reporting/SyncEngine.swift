import Foundation

public enum SyncStatus: Equatable, Sendable {
    /// Not started.
    case idle
    case connecting
    case connected
    case noNetwork
    case failing(ServerError)

    public var title: String {
        switch self {
        case .idle: "Off"
        case .connecting: "Connecting"
        case .connected: "Connected"
        case .noNetwork: ServerError.noNetwork.title
        case .failing(let error): error.title
        }
    }
}

/// What the screen shows about the connection.
public struct SyncState: Equatable, Sendable {
    public var status: SyncStatus = .idle
    public var lastSuccess: Date?
    public var counts = BufferCounts()
    /// The settings in force. `isFromServer` tells if a server ever gave them.
    public var settings: ServerSettings = .standard
    /// The server has confirmed this computer, and the name we sent (`nameOnServer`, nil means no name).
    public var isRegistered = false
    public var nameOnServer: String?
    /// The server refused the name. It is not sent again until the user changes it.
    public var nameRefused = false

    public init() {}

    /// How many reports wait for the server. The window shows this next to the "Send now" button.
    public var waitingReports: Int { counts.unsent }
}

/// What happened when the user asked to send the waiting reports at once ("Send now").
public enum SendNowResult: Equatable, Sendable {
    /// The try ran and ended well. `waiting` is how many reports still wait (new ones may have come meanwhile).
    case tried(waiting: Int)
    /// The try ran and the server could not be reached or refused. The reports stay in the store.
    case failed(ServerError)
    /// An earlier try was less than 30 seconds ago. Nothing was done. Try again in this many seconds.
    case tooSoon(retryInSeconds: Int)
    /// No report waits. Nothing was done and the 30 seconds do not start.
    case nothingWaiting
    /// Reports are being sent right now (by the normal round or by an earlier call). Nothing was done.
    case alreadySending
    /// Sending is not started (it is off, or no server address and key are set). Nothing was done.
    case notRunning
}

/// Keeps the connection to the server: pulls the settings, sends the reports that wait, pings,
/// and does what the server asks. One `step()` is one round of that.
///
/// Mistakes of the network do not stop it. It waits (longer and longer) and tries again, and the
/// reports stay in the store until the server has said it has them.
public actor SyncEngine {
    static let batchSize = 100
    static let firstBackoff: TimeInterval = 10
    static let longestBackoff: TimeInterval = 300
    static let rememberedCommands = 200
    /// "Send now" works at most once in this many seconds.
    public static let sendNowWindow: TimeInterval = 30

    private let api: ServerAPI
    private let store: ReportStore
    private let monitor: NetworkMonitor
    private let settings: SettingsBox
    private let deviceID: UUID
    private let files: ClientFiles?
    private let registrations: RegistrationStore?
    private let reportNow: @Sendable () -> Void
    private let onChange: @Sendable (SyncState) -> Void
    private let now: @Sendable () -> Date
    /// A server on this Mac does not need the network.
    private let ignoreMonitor: Bool

    private var state = SyncState()
    private var needsSettings = true
    private var registration: AcknowledgedRegistration?
    private var refused: AcknowledgedRegistration?
    private var pendingAcks: [CommandAck] = []
    private var runCommands: [CommandAck] = []
    private var backoff = SyncEngine.firstBackoff
    private var waiter: CheckedContinuation<Void, Never>?
    private var wakePending = false
    /// True while reports are being sent. It keeps the normal round and "Send now" from sending the same reports twice.
    private var flushing = false
    /// When the last "Send now" try started. Read from `now`, so a test can move the clock by hand.
    private var lastSendNow: Date?

    public init(
        api: ServerAPI,
        store: ReportStore,
        monitor: NetworkMonitor,
        settings: SettingsBox,
        deviceID: UUID,
        files: ClientFiles? = nil,
        registrations: RegistrationStore? = nil,
        ignoreMonitor: Bool = false,
        reportNow: @escaping @Sendable () -> Void,
        now: @escaping @Sendable () -> Date = { Date() },
        onChange: @escaping @Sendable (SyncState) -> Void = { _ in }
    ) {
        self.api = api
        self.store = store
        self.monitor = monitor
        self.settings = settings
        self.deviceID = deviceID
        self.files = files
        self.registrations = registrations
        self.ignoreMonitor = ignoreMonitor
        self.reportNow = reportNow
        self.now = now
        self.onChange = onChange
        // The settings the last connection gave us (from a file) are in force until the server says more.
        state.settings = settings.current
        registration = registrations?.load()
        state.isRegistered = registration != nil
        state.nameOnServer = registration?.name
    }

    public var currentState: SyncState { state }

    // MARK: - Running

    /// Goes on until the task is cancelled.
    public func run() async {
        let watcher = Task { [weak self, monitor] in
            for await _ in monitor.changes() { await self?.networkChanged() }
        }
        defer { watcher.cancel() }
        while !Task.isCancelled {
            let delay = await step()
            await waitForWake(delay)
        }
    }

    /// One round. Returns how long to wait before the next one.
    public func step() async -> Duration {
        await refreshCounts()
        guard ignoreMonitor || monitor.isOnline else {
            update { $0.status = .noNetwork }
            return .seconds(30)
        }
        do {
            try await talk()
            backoff = Self.firstBackoff
            update { $0.status = .connected }
            return .seconds(settings.current.pingIntervalSeconds)
        } catch let error as ServerError {
            return failed(with: error)
        } catch {
            return .seconds(1)
        }
    }

    /// A report is ready, a command came, or the network changed: do not wait for the timer.
    public nonisolated func wake() {
        Task { await self.wakeNow() }
    }

    private func wakeNow() {
        guard let waiter else {
            wakePending = true
            return
        }
        self.waiter = nil
        waiter.resume()
    }

    private func networkChanged() {
        backoff = Self.firstBackoff
        wakeNow()
    }

    private func waitForWake(_ delay: Duration) async {
        guard !wakePending else {
            wakePending = false
            return
        }
        let timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            // A stopped timer ends its sleep at once. It must not wake the engine in the middle of a round.
            guard !Task.isCancelled else { return }
            await self?.wakeNow()
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiter = $0 }
        } onCancel: {
            timer.cancel()
            self.wake()
        }
        timer.cancel()
    }

    // MARK: - One round

    private func talk() async throws {
        if state.status != .connected { update { $0.status = .connecting } }
        if needsSettings { try await pullSettings() }
        try await registerIfNeeded()
        try await flush()
        try await ping()
    }

    // MARK: - Send now

    /// The user asks to send the waiting reports at once. It sends only: no ping, no new report, and
    /// the normal rhythm of rounds is not touched (no timer is added or moved). At most one try in
    /// 30 seconds; an earlier call does nothing and says so in its result.
    /// - Returns: What happened. Only `tried` and `failed` mean that a send was tried.
    public func sendNow() async -> SendNowResult {
        guard !flushing else { return .alreadySending }
        flushing = true
        defer { flushing = false }
        guard await store.counts().unsent > 0 else { return .nothingWaiting }
        if let seconds = secondsUntilSendNowIsAllowed() { return .tooSoon(retryInSeconds: seconds) }
        lastSendNow = now()
        return await trySendNow()
    }

    /// How long "Send now" must still wait, in whole seconds (rounded up), or nil when it may run.
    /// A clock that went back does not block it.
    private func secondsUntilSendNowIsAllowed() -> Int? {
        guard let last = lastSendNow else { return nil }
        let elapsed = now().timeIntervalSince(last)
        guard elapsed >= 0, elapsed < Self.sendNowWindow else { return nil }
        return Int((Self.sendNowWindow - elapsed).rounded(.up))
    }

    /// Does the send of "Send now". A failure is shown in the status, like a failure of a normal round,
    /// but the waiting time of the normal rounds is left alone.
    private func trySendNow() async -> SendNowResult {
        if case .failure(let error) = await sendWaitingResult() {
            return sendNowFailed(error as? ServerError ?? .unreachable)
        }
        update { $0.status = .connected }
        return .tried(waiting: await store.counts().unsent)
    }

    /// Sends what waits and gives the outcome as a value, so the caller needs no `do` block.
    private func sendWaitingResult() async -> Result<Void, Error> {
        do {
            return .success(try await sendWaiting())
        } catch {
            return .failure(error)
        }
    }

    private func sendNowFailed(_ error: ServerError) -> SendNowResult {
        update { $0.status = error == .noNetwork ? .noNetwork : .failing(error) }
        return .failed(error)
    }

    // MARK: - Name

    /// The user saved the name: send it again, also when it did not change. This is also how a
    /// computer is registered again after the server lost it.
    public func nameSaved() {
        forgetRegistration()
        wakeNow()
    }

    private func forgetRegistration() {
        registration = nil
        refused = nil
        registrations?.save(nil)
        update {
            $0.isRegistered = false
            $0.nameOnServer = nil
            $0.nameRefused = false
        }
    }

    /// The server says it has no registration of this computer, for example after it lost its data.
    /// The name is then sent again at once. Only when we believed it was confirmed: a refused name
    /// stays refused, and an answer that does not say anything (an older server) changes nothing.
    private func registerAgainIfTheServerForgot(_ answer: PingAnswer) async throws {
        guard answer.registered == false, registration != nil else { return }
        forgetRegistration()
        try await registerIfNeeded()
    }

    /// Tells the server about this computer at the first connection, and again when the name is not
    /// the one the server has. A name the server refuses is not an error of the connection, so the
    /// reports go on.
    private func registerIfNeeded() async throws {
        let wanted = AcknowledgedRegistration(name: DeviceName.clean(settings.deviceName))
        guard registration != wanted, refused != wanted else { return }
        do {
            _ = try await api.registerDevice(deviceID, DeviceRegistration(deviceName: wanted.name))
        } catch ServerError.rejected {
            refused = wanted
            update { $0.nameRefused = true }
            return
        }
        registration = wanted
        refused = nil
        registrations?.save(wanted)
        update {
            $0.isRegistered = true
            $0.nameOnServer = wanted.name
            $0.nameRefused = false
        }
        markSuccess()
    }

    private func pullSettings() async throws {
        let fresh = try await api.fetchSettings()
        settings.update(server: fresh)
        files?.save(fresh)
        needsSettings = false
        update { $0.settings = settings.current }
        markSuccess()
    }

    /// Sends every report that waits, unless a send is already running (that one goes on until
    /// nothing waits, so doing nothing here loses nothing).
    private func flush() async throws {
        guard !flushing else { return }
        flushing = true
        defer { flushing = false }
        try await sendWaiting()
    }

    /// Sends every report that waits, oldest first, 100 at a time. A report is marked as sent
    /// only when the server's answer says it has it. Callers set `flushing` first.
    private func sendWaiting() async throws {
        while true {
            let batch = await store.unsent(limit: Self.batchSize)
            guard !batch.isEmpty else { break }
            let results = try await api.send(batch.map(\.report))
            try await record(results, for: batch)
            markSuccess()
            await refreshCounts()
        }
    }

    private func record(_ results: [ReportResult], for batch: [StoredReport]) async throws {
        let valid = results.filter { batch.indices.contains($0.index) }
        let accepted = valid.filter { $0.status != .rejected }.map { batch[$0.index].id }
        let refused = valid.filter { $0.status == .rejected }.map { batch[$0.index].id }
        // An answer that does not cover every report is not the answer of our server.
        guard Set(accepted + refused).count == batch.count else { throw ServerError.notOurServer }
        await store.mark(accepted, as: .sent)
        await store.mark(refused, as: .rejected)
    }

    private func ping() async throws {
        let counts = await store.counts()
        let request = PingRequest(deviceID: deviceID, unsentReports: counts.unsent, acks: pendingAcks)
        let answer = try await api.ping(request)
        pendingAcks = []
        for command in answer.commands { await run(command) }
        try await registerAgainIfTheServerForgot(answer)
        if answer.settingsVersion != settings.current.settingsVersion { try await pullSettings() }
        markSuccess()
        await refreshCounts()
    }

    // MARK: - Commands

    private func run(_ command: ServerCommand) async {
        if let earlier = runCommands.first(where: { $0.commandID == command.id }) {
            pendingAcks.append(earlier)
            return
        }
        let ack = CommandAck(commandID: command.id, result: await execute(command))
        runCommands = Array((runCommands + [ack]).suffix(Self.rememberedCommands))
        pendingAcks.append(ack)
    }

    private func execute(_ command: ServerCommand) async -> CommandAck.Result {
        switch command.type {
        case "set_interval": return setInterval(command.params)
        case "report_now": return requestReport()
        case "flush_buffer": return await attempt { try await self.flush() }
        case "clear_buffer": return await clearBuffer()
        case "pull_settings": return await attempt { try await self.pullSettings() }
        default: return .unsupported
        }
    }

    private func setInterval(_ params: [String: JSONValue]) -> CommandAck.Result {
        guard let seconds = params["report_interval_seconds"]?.number else { return .failed }
        guard seconds.rounded() == seconds, (1.0...86_400.0).contains(seconds) else { return .failed }
        settings.setIntervalFromCommand(Int(seconds))
        update { $0.settings = settings.current }
        return .done
    }

    private func requestReport() -> CommandAck.Result {
        reportNow()
        return .done
    }

    private func clearBuffer() async -> CommandAck.Result {
        await store.clear()
        await refreshCounts()
        return .done
    }

    private func attempt(_ work: () async throws -> Void) async -> CommandAck.Result {
        do {
            try await work()
            return .done
        } catch {
            return .failed
        }
    }

    // MARK: - Errors

    private func failed(with error: ServerError) -> Duration {
        needsSettings = true
        update { $0.status = error == .noNetwork ? .noNetwork : .failing(error) }
        return delay(after: error)
    }

    private func delay(after error: ServerError) -> Duration {
        switch error {
        case .noNetwork:
            return .seconds(30)
        case .maintenance(let seconds), .tooManyRequests(let seconds):
            return .seconds(min(max(seconds ?? 30, 5), Self.longestBackoff))
        case .wrongKey, .rejected:
            // Trying faster would change nothing. A new key or address wakes us.
            return .seconds(Self.longestBackoff)
        case .unreachable, .secureConnectionFailed, .notOurServer, .serverError:
            return growBackoff()
        }
    }

    private func growBackoff() -> Duration {
        let wait = backoff
        backoff = min(backoff * 2, Self.longestBackoff)
        return .seconds(wait)
    }

    // MARK: - State

    private func markSuccess() {
        update { $0.lastSuccess = now() }
    }

    private func refreshCounts() async {
        let counts = await store.counts()
        update { $0.counts = counts }
    }

    private func update(_ change: (inout SyncState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        state = next
        onChange(next)
    }
}
