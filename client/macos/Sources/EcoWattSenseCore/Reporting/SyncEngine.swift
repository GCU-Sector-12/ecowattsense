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

    /// Sends every report that waits, oldest first, 100 at a time. A report is marked as sent
    /// only when the server's answer says it has it.
    private func flush() async throws {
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
