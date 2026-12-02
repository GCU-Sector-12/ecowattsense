import AppKit
import Combine
import EcoWattSenseCore
import Foundation

/// What the model needs from the part that sends reports. The real one is `ReportingService`.
@MainActor
protocol ReportSending: AnyObject {
    var isRunning: Bool { get }
    func start(baseURL: URL, key: String, overrides: LocalOverrides, deviceName: String?) throws
    func setDeviceName(_ name: String?)
    func stop()
    func feed(_ snapshot: SystemPowerSnapshot)
    func willSleep()
    func sendNow() async -> SendNowResult
}

extension ReportingService: ReportSending {}

extension ReportSending {
    /// A sender that cannot send at once (a test double) says so. `ReportingService` has its own `sendNow()`.
    func sendNow() async -> SendNowResult { .notRunning }
}

/// Connects the settings to the sending of reports, and tells the screens how it goes.
///
/// Nothing is sent unless the user turned "Send reports" on and gave an address and a key.
/// The demo mode never sends: its numbers are made up.
@MainActor
final class ReportingModel: ObservableObject {
    /// The key can also come from the environment (`EWS_CLIENT_KEY`), for tests. It is not saved.
    static let environmentKeyName = "EWS_CLIENT_KEY"

    @Published private(set) var state = SyncState()
    /// True while sending is on in the settings.
    @Published private(set) var enabled = false
    /// Why sending cannot start: no address, no key.
    @Published private(set) var problem: String?
    @Published private(set) var testResult: String?
    @Published private(set) var isTesting = false

    private let settings: AppSettings
    private let secrets: SecretStore
    private let environment: [String: String]
    private let overrides: LocalOverrides
    private let isDemo: Bool
    private let files: ClientFiles
    private let makeSender: (@escaping @Sendable (SyncState) -> Void) -> ReportSending
    private let tester: (URL, String) async -> Result<ServerSettings, ServerError>
    private var sender: ReportSending?
    private var subscriptions = Set<AnyCancellable>()

    init(
        settings: AppSettings,
        secrets: SecretStore = KeychainSecretStore(service: Bundle.main.bundleIdentifier ?? "uk.co.ecowattsense.mac"),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        overrides: LocalOverrides = ReportingModel.launchOverrides(),
        isDemo: Bool = false,
        files: ClientFiles = ReportingModel.launchFiles(),
        makeSender: @escaping (@escaping @Sendable (SyncState) -> Void) -> ReportSending = {
            ReportingService(files: ReportingModel.launchFiles(), onChange: $0)
        },
        tester: @escaping (URL, String) async -> Result<ServerSettings, ServerError> = { await ReportingService.test(baseURL: $0, key: $1) }
    ) {
        self.settings = settings
        self.secrets = secrets
        self.environment = environment
        self.overrides = overrides
        self.isDemo = isDemo
        self.files = files
        self.makeSender = makeSender
        self.tester = tester
    }

    /// `-reportInterval 10 -pingInterval 5` on the command line, for trying things fast. Never saved.
    static func launchOverrides() -> LocalOverrides {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        func seconds(_ key: String) -> Int? {
            guard let text = arguments[key] as? String, let value = Int(text), value > 0 else { return nil }
            return value
        }
        return LocalOverrides(reportIntervalSeconds: seconds("reportInterval"), pingIntervalSeconds: seconds("pingInterval"))
    }

    /// `-filesFolder /some/folder` keeps the files of the client (ID, buffer, settings) in that folder,
    /// for trying a first start without touching the real files. Never saved.
    static func launchFiles() -> ClientFiles {
        files(from: UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain))
    }

    static func files(from arguments: [String: Any]) -> ClientFiles {
        guard let path = arguments["filesFolder"] as? String, !path.isEmpty else { return .standard() }
        return ClientFiles(directory: URL(fileURLWithPath: path, isDirectory: true))
    }

    // MARK: - Starting

    /// Follows the settings from now on, and goes to sleep and wakes with the Mac.
    func start() {
        settings.$sendReports
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.apply() }
            .store(in: &subscriptions)
        settings.$serverURL
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.apply() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.sender?.willSleep() }
            .store(in: &subscriptions)
    }

    /// Starts, restarts or stops the sending to match the settings.
    func apply() {
        enabled = settings.sendReports && !isDemo
        guard enabled else {
            stopSending()
            return
        }
        guard let url = ServerAddress.parse(settings.serverURL) else {
            stopSending(because: addressProblem)
            return
        }
        guard let key = resolvedKey() else {
            stopSending(because: "Paste the key of the server and press Save.")
            return
        }
        startSending(to: url, key: key)
    }

    private func startSending(to url: URL, key: String) {
        let sender = self.sender ?? makeSender { [weak self] state in
            Task { @MainActor in self?.state = state }
        }
        self.sender = sender
        do {
            try sender.start(baseURL: url, key: key, overrides: overrides, deviceName: DeviceName.clean(settings.deviceName))
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func stopSending(because reason: String? = nil) {
        sender?.stop()
        problem = reason
        state = SyncState()
    }

    private var addressProblem: String {
        guard settings.serverURL.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "The address must start with https://. http:// is only allowed for this Mac and the local network."
        }
        return "Enter the address of the server."
    }

    /// The environment wins, so a test run does not need the Keychain (and does not ask for it).
    private func resolvedKey() -> String? {
        if let key = environment[Self.environmentKeyName], !key.isEmpty { return key }
        guard settings.serverKeySaved else { return nil }
        return secrets.read()
    }

    // MARK: - The name of this Mac

    /// Keeps the name and sends it to the server now, also when it did not change.
    func saveDeviceName(_ text: String) {
        let clean = DeviceName.clean(text)
        settings.deviceName = clean ?? ""
        sender?.setDeviceName(clean)
    }

    /// Where the name is: not sent yet, sent, or refused.
    var deviceNameStatus: String {
        guard enabled, problem == nil else { return "Sent when sending is on." }
        guard !state.nameRefused else { return "The server refused this name." }
        let wanted = DeviceName.clean(settings.deviceName)
        guard state.isRegistered, state.nameOnServer == wanted else { return "Not sent yet." }
        return wanted == nil ? "Registered without a name." : "Sent to the server."
    }

    // MARK: - The key

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try secrets.save(trimmed)
            settings.serverKeySaved = true
            apply()
        } catch {
            problem = error.localizedDescription
        }
    }

    func removeKey() {
        secrets.remove()
        settings.serverKeySaved = false
        apply()
    }

    // MARK: - Test

    func testConnection() async {
        guard let url = ServerAddress.parse(settings.serverURL) else {
            testResult = addressProblem
            return
        }
        guard let key = resolvedKey() else {
            testResult = "Paste the key of the server and press Save."
            return
        }
        isTesting = true
        defer { isTesting = false }
        switch await tester(url, key) {
        case .success(let server): testResult = "Connected. Reports every \(server.reportIntervalSeconds) s."
        case .failure(let error): testResult = error.message
        }
    }

    // MARK: - Send now

    /// The "Send now" button of the window. Sends the waiting reports at once, at most one try in 30 seconds.
    func sendNow() async -> SendNowResult {
        guard let sender else { return .notRunning }
        return await sender.sendNow()
    }

    /// True when sending is on and an address and a key are set, so "Send now" can work.
    var canSend: Bool {
        enabled && problem == nil
    }

    /// The settings in force: the ones the running service holds, else the last the server gave (from the file).
    /// The history uses their idle and unused thresholds to tell Active, Idle and Unused, like the reports.
    var settingsInForce: ServerSettings {
        enabled ? state.settings : fileSettings
    }

    private lazy var fileSettings: ServerSettings = files.loadServerSettings() ?? .standard

    // MARK: - From the live source

    func feed(_ snapshot: SystemPowerSnapshot) {
        sender?.feed(snapshot)
    }

    // MARK: - What the screens show

    /// The price in force: the server's while it is connected or remembered, else the one in the settings.
    func pencePerKilowattHour(local: Double) -> Double {
        usesServerPrice ? state.settings.pencePerKilowattHour : local
    }

    var usesServerPrice: Bool {
        enabled && state.settings.isFromServer
    }

    var statusTitle: String {
        guard enabled else { return "Off" }
        guard problem == nil else { return "Not set up" }
        return state.status.title
    }

    /// A line for the user: what is wrong, or what is going on.
    var statusDetail: String {
        guard enabled else { return "Reports are not sent." }
        if let problem { return problem }
        switch state.status {
        case .failing(let error): return error.message
        case .noNetwork: return ServerError.noNetwork.message
        case .idle, .connecting, .connected: return ""
        }
    }

    var symbol: String {
        guard problem == nil else { return "exclamationmark.icloud" }
        switch state.status {
        case .idle, .connecting: return "icloud"
        case .connected: return "checkmark.icloud"
        case .noNetwork: return "icloud.slash"
        case .failing: return "exclamationmark.icloud"
        }
    }
}
