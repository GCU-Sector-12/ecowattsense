import Combine
import EcoWattSenseCore
import Foundation

/// One moment on the chart. Not every line has a value at every moment:
/// whole Mac lines come from the battery controller, CPU and GPU from powermetrics.
struct PowerPoint: Identifiable {
    let id: Int
    let time: Date
    /// Watts per line. Battery is signed: above 0 charging, below 0 draining.
    let values: [ChartSeries: Double]
}

/// Two live sources feed this model, and neither needs a password:
/// - whole Mac power from the battery controller and the SMC
/// - CPU, GPU, Neural Engine, memory and display engine from the chip's energy counters (IOReport)
/// powermetrics needs root. After a one-time setup (Scripts/install-passwordless-powermetrics.sh)
/// it runs without a password. Otherwise the macOS password dialog is the fallback, on request.
@MainActor
final class LivePowerModel: ObservableObject {
    /// State of the chip detail (CPU, GPU, Neural Engine, memory, display engine).
    enum Status: Equatable {
        case stopped
        case starting
        case waitingForPassword
        case running
        case failed(String)
    }

    // Rare changes publish at once.
    @Published private(set) var status: Status = .stopped
    @Published private(set) var systemError: String?

    // The numbers change every second. They are NOT @Published: each one would redraw the
    // whole window. `requestRefresh()` redraws once a second, and not at all while nobody
    // looks (see `RefreshGate`).
    private(set) var latest: PowerSample?
    /// CPU, GPU, Neural Engine and the rest, all from the same second.
    private(set) var breakdown: PowerBreakdown?
    private(set) var system: SystemPowerSnapshot?
    private(set) var history: [PowerPoint] = []

    /// One signal per whole Mac reading, also while no window is open. The menu bar title uses it.
    let systemUpdates = PassthroughSubject<Void, Never>()

    /// The readings themselves, for whoever builds reports from them.
    let snapshotUpdates = PassthroughSubject<SystemPowerSnapshot, Never>()

    /// Whether the main window is on screen. The 24 hour views read the history again when it comes back.
    let windowVisibility = CurrentValueSubject<Bool, Never>(true)

    /// True when the numbers are synthetic (`-demo YES`).
    let isDemo: Bool

    /// Tried in this order. The first one that works is used.
    private let sources: [PowerSource]
    /// Tried when the user asks to use the administrator password for this session.
    private let fallbackSources: [PowerSource]
    private let systemSource: SystemPowerSource
    private let historyWindow: TimeInterval = 300  // keep 5 minutes
    private var task: Task<Void, Never>?
    private var systemTask: Task<Void, Never>?
    private var pointCount = 0
    private var matcher = ChipMatcher()
    private var activeArrivalDelay: TimeInterval = 0
    private var gate = RefreshGate(interval: 1.0)
    private var windowVisible = true
    private var popoverShown = false

    /// Stop reading the chip detail while nobody looks. That also ends the root powermetrics.
    /// Measured: the readings and powermetrics cost about 6 to 7% of a core together.
    var pausesWhenHidden = true {
        didSet { applyVisibility() }
    }
    private var chipsWanted = false
    private var pausedForHiding = false
    /// The password dialog cannot be answered again by itself, so that one is never paused.
    private var usingPasswordFallback = false

    // Energy. Whole Mac when the battery controller works, else CPU + GPU + ANE.
    private var systemMillijoules = 0.0
    private var systemSeconds = 0.0
    private var lastSystemDate: Date?
    private var sampleMillijoules = 0.0
    private var sampleSeconds = 0.0

    init(
        sources: [PowerSource],
        fallbackSources: [PowerSource] = [],
        systemSource: SystemPowerSource,
        isDemo: Bool = false
    ) {
        self.sources = sources
        self.fallbackSources = fallbackSources
        self.systemSource = systemSource
        self.isDemo = isDemo
    }

    convenience init(
        source: PowerSource,
        systemSource: SystemPowerSource,
        isDemo: Bool = false
    ) {
        self.init(sources: [source], systemSource: systemSource, isDemo: isDemo)
    }

    /// Real sources, or demo sources when the app starts with `-demo YES`.
    static func make() -> LivePowerModel {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "demo") else {
            return LivePowerModel(
                sources: [
                    IOReportPowerSource(pump: .sudo),     // CPU, GPU, memory, display. Needs the one-time setup.
                    SudoPowerSource(),                    // CPU, GPU, Neural Engine. Needs the one-time setup.
                    IOReportPowerSource(),                // Works if something else keeps the counters moving.
                ],
                fallbackSources: [
                    IOReportPowerSource(pump: .passwordDialog),  // CPU, GPU, memory, display. One password.
                    FifoPowerSource.administratorPrompt,         // CPU, GPU, Neural Engine only.
                ],
                systemSource: RegistrySystemPowerSource()
            )
        }
        return LivePowerModel(
            source: DemoPowerSource(),
            systemSource: DemoSystemSource(state: demoState(defaults.string(forKey: "demoPower"))),
            isDemo: true
        )
    }

    private static func demoState(_ name: String?) -> PowerSourceState {
        switch name {
        case "charging": return .charging
        case "plugged": return .pluggedIn
        default: return .battery
        }
    }

    // MARK: - Who is looking

    /// The main window is on screen or not. Nothing is redrawn while it is not.
    func setWindowVisible(_ visible: Bool) {
        windowVisible = visible
        windowVisibility.send(visible)
        applyVisibility()
        guard visible else { return }
        requestRefresh(force: true)
    }

    /// The small window of the menu bar item is open or not.
    func setPopoverShown(_ shown: Bool) {
        popoverShown = shown
        applyVisibility()
        guard shown else { return }
        requestRefresh(force: true)
    }

    /// Stops the chip detail when nobody looks, and starts it again when somebody does.
    private func applyVisibility() {
        guard chipsWanted, !usingPasswordFallback else { return }
        guard pausesWhenHidden, !(windowVisible || popoverShown) else {
            resumeChipsIfPaused()
            return
        }
        pauseChips()
    }

    private func pauseChips() {
        guard task != nil else { return }
        task?.cancel()
        task = nil
        pausedForHiding = true
        latest = nil
        breakdown = nil
        matcher = ChipMatcher()
        status = .stopped
    }

    private func resumeChipsIfPaused() {
        guard pausedForHiding else { return }
        pausedForHiding = false
        startChips()
    }

    /// Tells the views that the numbers changed. At most once a second, and only if someone looks.
    private func requestRefresh(force: Bool = false) {
        guard windowVisible || popoverShown else { return }
        guard let wait = gate.request(at: Date(), force: force) else { return }
        Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait), tolerance: .milliseconds(200)) }
            gate.didRefresh(at: Date())
            objectWillChange.send()
        }
    }

    // MARK: - What the views read

    /// powermetrics, with the administrator password, can be tried when the chip counters fail.
    var canUsePowermetrics: Bool {
        !fallbackSources.isEmpty && task == nil
    }

    var hasWholeMac: Bool {
        system != nil
    }

    /// Energy since start in Wh, whole Mac when we have it.
    var energyWattHours: Double {
        (hasWholeMac ? systemMillijoules : sampleMillijoules) / 3_600_000
    }

    var averageWatts: Double {
        let seconds = hasWholeMac ? systemSeconds : sampleSeconds
        guard seconds > 0 else { return 0 }
        return (hasWholeMac ? systemMillijoules : sampleMillijoules) / seconds / 1000
    }

    /// The newest points that fit in `minutes`. The window ends at the newest time of ANY
    /// point. The point added last is not always the newest: whole Mac readings and chip
    /// samples are dated differently, so the one added last can be older than the one before.
    func history(lastMinutes minutes: Int) -> [PowerPoint] {
        guard let window = ChartWindow.span(of: history, minutes: minutes) else { return [] }
        return history.filter { window.contains($0.time) }
    }

    // MARK: - Whole Mac (no password)

    func startSystem() {
        guard systemTask == nil else { return }
        systemTask = Task { await consumeSystem() }
    }

    private func consumeSystem() async {
        do {
            for try await snapshot in systemSource.snapshots() {
                receive(snapshot)
            }
        } catch {
            systemError = error.localizedDescription
        }
    }

    private func receive(_ snapshot: SystemPowerSnapshot) {
        // Real time between readings. A long gap (sleep) counts as at most 5 s.
        let gap = snapshot.date.timeIntervalSince(lastSystemDate ?? snapshot.date)
        let seconds = min(max(gap, 0), 5)
        lastSystemDate = snapshot.date

        system = snapshot
        systemSeconds += seconds
        systemMillijoules += snapshot.systemLoadMilliwatts * seconds
        appendPoint(time: snapshot.date, values: [
            .wholeMac: snapshot.systemLoadMilliwatts / 1000,
            .wall: snapshot.wallEstimateMilliwatts / 1000,
            .battery: snapshot.batteryMilliwatts / 1000,
        ])
        pairWithChips(snapshot)
        systemUpdates.send()
        snapshotUpdates.send(snapshot)
        requestRefresh()
    }

    /// Whole Mac minus chips only makes sense for the same second. The snapshot
    /// is dated when it really happened, so we take the chip sample of that second,
    /// not the newest one. The chip sample came in earlier (the SMC is late).
    private func pairWithChips(_ snapshot: SystemPowerSnapshot) {
        guard let chips = matcher.match(snapshot.date) else { return }
        let parts = PowerBreakdown(chips: chips, wholeMacMilliwatts: snapshot.systemLoadMilliwatts)
        breakdown = parts
        appendPoint(time: snapshot.date, values: [.rest: (parts.restMilliwatts ?? 0) / 1000])
    }

    // MARK: - CPU, GPU, Neural Engine (needs root)

    /// Reads the chip detail without asking for a password. Starts with the app.
    func startChips() {
        guard task == nil else { return }
        chipsWanted = true
        usingPasswordFallback = false
        status = .starting
        task = Task { await consume(sources) }
    }

    /// Fallback: powermetrics through the macOS password dialog, for this session.
    func startChipsWithPassword() {
        guard task == nil, !fallbackSources.isEmpty else { return }
        chipsWanted = true
        usingPasswordFallback = true
        status = .waitingForPassword
        task = Task { await consume(fallbackSources) }
    }

    func stop() {
        chipsWanted = false
        pausedForHiding = false
        task?.cancel()
        task = nil
        latest = nil
        breakdown = nil
        matcher = ChipMatcher()
        status = .stopped
        requestRefresh(force: true)
    }

    /// Tries the sources one after the other. When one fails (no setup, counters
    /// not moving, process ended), the next one takes over.
    private func consume(_ chain: [PowerSource]) async {
        var failures: [Error] = []
        for chipSource in chain {
            activeArrivalDelay = chipSource.arrivalDelay
            do {
                for try await sample in chipSource.samples() {
                    receive(sample)
                }
                guard !Task.isCancelled else { return }
                finish(with: .stopped)
                return
            } catch {
                guard !Task.isCancelled else { return }
                failures.append(error)
                // The user said no to the password. Do not ask again with the next source.
                if (error as? PowerMetricsError) == .adminCancelled { break }
            }
        }
        finish(with: .failed(Self.summary(of: failures)))
    }

    /// One message for all the failures. The missing setup is the one the user can fix.
    static func summary(of failures: [Error]) -> String {
        let needsSetup = failures.contains { ($0 as? PowerMetricsError) == .passwordlessNotSet }
        guard needsSetup else { return failures.last?.localizedDescription ?? "No chip readings." }
        return "CPU, GPU and memory need a one-time setup: run Scripts/install-passwordless-powermetrics.sh in Terminal. After that there is no password."
    }

    /// Ignored when `stop()` already ran, so a late result cannot overwrite it.
    private func finish(with newStatus: Status) {
        guard task != nil else { return }
        task = nil
        status = newStatus
        guard case .failed = newStatus else { return }
        // Old chip numbers must not stay on screen as if they were current.
        latest = nil
        breakdown = nil
    }

    private func receive(_ sample: PowerSample) {
        status = .running
        latest = sample
        sampleSeconds += sample.elapsedSeconds
        sampleMillijoules += sample.totalMillijoules

        // The line is drawn where the second really was, not when the sample arrived.
        let middle = matcher.add(sample, arrivedAt: Date(), arrivalDelay: activeArrivalDelay)
        appendPoint(time: middle, values: chipValues(sample))
        requestRefresh()

        // With a whole Mac reading, the rest is worked out when that reading comes
        // (see pairWithChips). Without one there is nothing to pair with.
        guard systemError != nil else { return }
        breakdown = PowerBreakdown(chips: sample, wholeMacMilliwatts: nil)
    }

    private func chipValues(_ sample: PowerSample) -> [ChartSeries: Double] {
        var values: [ChartSeries: Double] = [
            .cpu: sample.cpuMilliwatts / 1000,
            .gpu: sample.gpuMilliwatts / 1000,
            .ane: sample.aneMilliwatts / 1000,
        ]
        values[.memory] = sample.memoryMilliwatts.map { $0 / 1000 }
        values[.display] = sample.displayMilliwatts.map { $0 / 1000 }
        return values
    }

    // MARK: - Chart

    private func appendPoint(time: Date, values: [ChartSeries: Double]) {
        pointCount += 1
        history.append(PowerPoint(id: pointCount, time: time, values: values))
        let cutoff = time.addingTimeInterval(-historyWindow)
        history.removeAll { $0.time < cutoff }
    }
}
