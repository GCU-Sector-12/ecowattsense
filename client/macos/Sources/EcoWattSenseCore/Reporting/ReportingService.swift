import Foundation

/// Holds a value that is set a little later. It breaks the loop between the recorder (which wakes
/// the engine) and the engine (which asks the recorder for a report).
final class Late<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?

    var value: Value? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            stored = newValue
        }
    }
}

/// Everything that sends reports, put together: the recorder that makes them and the engine that
/// brings them to the server. The app starts it when the user turns "Send reports" on.
@MainActor
public final class ReportingService {
    private let files: ClientFiles
    private let probe: ActivityProbe
    private let monitor: NetworkMonitor
    private let onChange: @Sendable (SyncState) -> Void
    private var recorder: ReportRecorder?
    private var engine: SyncEngine?
    private var settings: SettingsBox?
    private var task: Task<Void, Never>?

    public init(
        files: ClientFiles = .standard(),
        probe: ActivityProbe = MacActivityProbe(),
        monitor: NetworkMonitor = PathNetworkMonitor(),
        onChange: @escaping @Sendable (SyncState) -> Void
    ) {
        self.files = files
        self.probe = probe
        self.monitor = monitor
        self.onChange = onChange
    }

    public var isRunning: Bool { task != nil }

    /// Starts, or starts again with a new address or key.
    public func start(
        baseURL: URL,
        key: String,
        overrides: LocalOverrides = LocalOverrides(),
        deviceName: String? = nil
    ) throws {
        stop()
        let deviceID = try files.deviceID()
        let api = HTTPServerAPI(baseURL: baseURL, key: key)
        let settings = SettingsBox(server: files.loadServerSettings() ?? .standard, overrides: overrides)
        settings.setDeviceName(deviceName)
        self.settings = settings
        let store = FileReportStore(file: files.reports)
        let lateRecorder = Late<ReportRecorder>()
        let engine = SyncEngine(
            api: api,
            store: store,
            monitor: monitor,
            settings: settings,
            deviceID: deviceID,
            files: files,
            registrations: files.registrationStore,
            ignoreMonitor: api.isLocal,
            reportNow: { lateRecorder.value?.send(.reportNow) },
            onChange: onChange
        )
        let recorder = ReportRecorder(
            deviceID: deviceID, probe: probe, store: store, settings: settings,
            onReport: { engine.wake() }
        )
        lateRecorder.value = recorder
        self.recorder = recorder
        self.engine = engine
        task = Task { await engine.run() }
    }

    public func stop() {
        task?.cancel()
        task = nil
        recorder?.stop()
        recorder = nil
        engine = nil
        settings = nil
    }

    /// The user saved the name of this Mac. It goes to the server now, also when it did not change.
    public func setDeviceName(_ name: String?) {
        settings?.setDeviceName(name)
        guard let engine else { return }
        Task { await engine.nameSaved() }
    }

    /// The user asks to send the waiting reports at once ("Send now" button). At most one try in 30
    /// seconds. Does nothing, and says so, when the service is not running. The number of waiting
    /// reports is in `SyncState.waitingReports`, given to `onChange`.
    public func sendNow() async -> SendNowResult {
        guard let engine else { return .notRunning }
        return await engine.sendNow()
    }

    /// One whole Mac reading from the app's live source.
    public func feed(_ snapshot: SystemPowerSnapshot) {
        recorder?.send(.reading(snapshot))
    }

    /// The Mac is going to sleep: what was measured so far becomes a short report.
    public func willSleep() {
        recorder?.send(.willSleep)
    }

    /// Tries once, without saving anything. For the "Test connection" button.
    public static func test(baseURL: URL, key: String) async -> Result<ServerSettings, ServerError> {
        do {
            return .success(try await HTTPServerAPI(baseURL: baseURL, key: key).fetchSettings())
        } catch let error as ServerError {
            return .failure(error)
        } catch {
            return .failure(.unreachable)
        }
    }
}
