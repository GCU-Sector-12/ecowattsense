import Foundation
@testable import EcoWattSenseCore

/// A folder that is new for each test. It is removed when the test run ends.
func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ews-tests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    TestCleanup.remember(url.path)
    return url
}

/// Remembers what the tests made and removes it when the process ends (the test runner ends with `exit`).
/// Without it every run left more folders in the temporary directory.
enum TestCleanup {
    nonisolated(unsafe) private static var paths: [String] = []
    nonisolated(unsafe) private static var isSet = false
    private static let lock = NSLock()

    static func remember(_ path: String) {
        lock.lock()
        defer { lock.unlock() }
        paths.append(path)
        guard !isSet else { return }
        isSet = true
        atexit { TestCleanup.removeAll() }
    }

    private static func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        for path in paths { try? FileManager.default.removeItem(atPath: path) }
    }
}

/// Waits for something that happens on another task. Fails the wait after the timeout.
func eventually(timeout: TimeInterval = 3, _ condition: () async -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

/// The moment the tests call "now". The reports of `makeReport` are a few seconds after it.
let testNow = Date(timeIntervalSince1970: 1_800_000_000)

/// A store in a new folder with a fixed clock, so the tests do not depend on today's date.
func makeStore(window: TimeInterval = FileReportStore.defaultWindow, maxReports: Int = 20_000, file: URL? = nil) -> FileReportStore {
    FileReportStore(
        file: file ?? temporaryDirectory().appendingPathComponent("reports.json"),
        window: window,
        maxReports: maxReports,
        now: { testNow }
    )
}

func makeReport(
    _ second: Int,
    device: UUID = UUID(uuidString: "5F0C1E7A-3B9D-4C1E-8A52-0D6E4F7B9A11")!,
    energy: Int64? = 1_000_000,
    onBattery: Bool = false
) -> Report {
    Report(
        deviceID: device,
        timestamp: Date(timeIntervalSince1970: 1_800_000_000 + Double(second)),
        intervalSeconds: 300,
        state: .active,
        idleSeconds: 3,
        cpuPercent: 10,
        screenLocked: false,
        onBattery: onBattery,
        energyMicrojoules: energy
    )
}

final class FakeProbe: ActivityProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var idle = 0
    private var locked = false
    private var cpuReadings: [Double?] = []

    func setIdle(_ seconds: Int) { withLock { idle = seconds } }
    func setLocked(_ value: Bool) { withLock { locked = value } }
    /// What the next calls of `cpuPercentSinceLastCall` return, in order. After that: nil.
    func setCPU(_ readings: [Double?]) { withLock { cpuReadings = readings } }

    func idleSeconds() -> Int { withLock { idle } }
    func screenLocked() -> Bool { withLock { locked } }
    func cpuPercentSinceLastCall() -> Double? {
        withLock { cpuReadings.isEmpty ? nil : cpuReadings.removeFirst() }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

final class FakeNetwork: NetworkMonitor, @unchecked Sendable {
    private let lock = NSLock()
    private var online: Bool

    init(online: Bool = true) { self.online = online }

    var isOnline: Bool {
        lock.lock()
        defer { lock.unlock() }
        return online
    }

    func setOnline(_ value: Bool) {
        lock.lock()
        online = value
        lock.unlock()
    }

    func changes() -> AsyncStream<Bool> { AsyncStream { _ in } }
}

/// A server that does what the test tells it. It remembers what it was asked.
final class FakeAPI: ServerAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var _failure: ServerError?
    private var _settings = ServerSettings.standard
    private var _results: (@Sendable ([Report]) -> [ReportResult])?
    private var _pingAnswers: [PingAnswer] = []
    private var _registrationFailure: ServerError?
    private(set) var registrations: [DeviceRegistration] = []
    private(set) var settingsCalls = 0
    private(set) var batches: [[Report]] = []
    private(set) var pings: [PingRequest] = []

    init() {
        _settings.settingsVersion = 1
    }

    /// Every call fails with this error until it is set to nil.
    func fail(with error: ServerError?) { withLock { _failure = error } }
    func serve(settings: ServerSettings) { withLock { _settings = settings } }
    func answerReports(_ results: @escaping @Sendable ([Report]) -> [ReportResult]) { withLock { _results = results } }
    /// Only the registration of the name fails with this error.
    func failRegistration(with error: ServerError?) { withLock { _registrationFailure = error } }
    /// The next pings are answered with these, in order. After that: an answer with no commands.
    func queuePing(_ answer: PingAnswer) { withLock { _pingAnswers.append(answer) } }

    func fetchSettings() async throws -> ServerSettings {
        try withLock {
            settingsCalls += 1
            if let _failure { throw _failure }
            return _settings
        }
    }

    func registerDevice(_ id: UUID, _ registration: DeviceRegistration) async throws -> DeviceAnswer {
        try withLock {
            if let _failure { throw _failure }
            if let _registrationFailure { throw _registrationFailure }
            registrations.append(registration)
            return DeviceAnswer(deviceID: id, deviceName: registration.deviceName, created: registrations.count == 1)
        }
    }

    func send(_ reports: [Report]) async throws -> [ReportResult] {
        try withLock {
            if let _failure { throw _failure }
            batches.append(reports)
            guard let _results else { return Self.allCreated(reports) }
            return _results(reports)
        }
    }

    func ping(_ request: PingRequest) async throws -> PingAnswer {
        try withLock {
            pings.append(request)
            if let _failure { throw _failure }
            guard !_pingAnswers.isEmpty else { return PingAnswer(settingsVersion: _settings.settingsVersion, commands: []) }
            return _pingAnswers.removeFirst()
        }
    }

    static func allCreated(_ reports: [Report]) -> [ReportResult] {
        reports.indices.map { ReportResult(index: $0, status: .created, error: nil) }
    }

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

/// Counts calls from another task.
final class Counter: @unchecked Sendable {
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

/// A clock the test moves by hand, so the tests of "once in 30 seconds" need no waiting.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = testNow) { current = start }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

/// A server whose `send` waits until the test lets it go. It shows what the engine does while a send is running.
final class BlockingAPI: ServerAPI, @unchecked Sendable {
    private let inner = FakeAPI()
    private let gate = AsyncStream<Void>.makeStream()
    /// How many times `send` was called.
    let sendCalls = Counter()

    /// Lets one waiting `send` go on.
    func release() { gate.continuation.yield() }

    func fetchSettings() async throws -> ServerSettings { try await inner.fetchSettings() }

    func registerDevice(_ id: UUID, _ registration: DeviceRegistration) async throws -> DeviceAnswer {
        return try await inner.registerDevice(id, registration)
    }

    func send(_ reports: [Report]) async throws -> [ReportResult] {
        sendCalls.increment()
        var turn = gate.stream.makeAsyncIterator()
        _ = await turn.next()
        return try await inner.send(reports)
    }

    func ping(_ request: PingRequest) async throws -> PingAnswer { try await inner.ping(request) }
}
