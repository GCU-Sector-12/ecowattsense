import Foundation
import EcoWattSenseCore

// Probe CLI for the hardware power readings.
//   .build/debug/ewsprobe --system              whole Mac power and battery/adapter state (no root)
//   .build/debug/ewsprobe --watch 20            20 s of aligned readings with a balance check (no root)
//   .build/debug/ewsprobe --smc-log 60          raw SMC keys 8 times a second as CSV (for Tools/sync-check)
//   .build/debug/ewsprobe --chip 10             10 s from the chip counters alone. They only move while powermetrics runs
//   .build/debug/ewsprobe --chip-pump 10        the same, with a passwordless powermetrics next to it (needs the one-time setup)
//   .build/debug/ewsprobe --chip-dialog 10      the same, with powermetrics started through the password dialog
//   .build/debug/ewsprobe --activity            idle time, screen lock and CPU load, as the reports see them (no root)
//   EWS_CLIENT_KEY=... .build/debug/ewsprobe --send 35 --server http://127.0.0.1:8000 [--report-interval 10] [--ping-interval 5] [--files DIR] [--device-name "Lab 1 PC 03"]
//                                               runs the real reporting for 35 s: SMC readings, reports, buffer, server.
//                                               The key comes from the environment, never from the command line.
//   sudo .build/debug/ewsprobe                  runs powermetrics (3 samples, 1 s each)
//   .build/debug/ewsprobe --file sample.plist   parses a saved powermetrics capture (no root)

func load() throws -> [PowerSample] {
    let args = CommandLine.arguments
    guard args.count == 3, args[1] == "--file" else {
        return try PowerMetricsRunner.run(sampleCount: 3)
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    return try PowerMetricsParser.parseStream(data)
}

func line(_ number: Int, _ sample: PowerSample) -> String {
    String(
        format: "#%d  %.2f s  CPU %6.0f mW  GPU %6.0f mW  ANE %6.0f mW  total %6.0f mW  energy %lld uJ",
        number, sample.elapsedSeconds,
        sample.cpuMilliwatts, sample.gpuMilliwatts, sample.aneMilliwatts,
        sample.totalMilliwatts, sample.energyMicrojoules
    )
}

func watts(_ milliwatts: Double) -> String {
    String(format: "%.2f W", milliwatts / 1000)
}

func describe(_ snapshot: SystemPowerSnapshot) -> [String] {
    [
        "state:            \(snapshot.state.rawValue)  (battery \(snapshot.batteryPercent)%)",
        "whole Mac:        \(watts(snapshot.systemLoadMilliwatts))",
        "battery pack:     \(watts(snapshot.batteryMilliwatts))  (negative = draining)",
        "adapter output:   \(watts(snapshot.adapterInputMilliwatts))",
        "adapter loss:     \(watts(snapshot.adapterLossMilliwatts))",
        "from the wall:    \(watts(snapshot.wallEstimateMilliwatts))  (estimate)",
        "adapter rating:   \(snapshot.adapterRatedWatts.map { "\($0) W" } ?? "none")",
        "time left:        \(snapshot.minutesRemaining.map { "\($0) min" } ?? "-")",
        "time to full:     \(snapshot.minutesToFull.map { "\($0) min" } ?? "-")",
    ]
}

/// adapter - whole Mac - battery. Zero when the readings are from the same moment.
/// Battery power is negative while it gives power, and the adapter is 0 on battery.
func balanceLine(_ snapshot: SystemPowerSnapshot) -> String {
    let balance = snapshot.adapterInputMilliwatts - snapshot.systemLoadMilliwatts - snapshot.batteryMilliwatts
    return String(
        format: "%-9@ whole %6.2f W   adapter %6.2f W   battery %7.2f W   balance %6.2f W",
        snapshot.state.rawValue as NSString,
        snapshot.systemLoadMilliwatts / 1000, snapshot.adapterInputMilliwatts / 1000,
        snapshot.batteryMilliwatts / 1000, balance / 1000
    )
}

/// Goes through the same source the app uses, so the real polling rhythm is what is tested.
func watch(seconds: Double) async throws {
    let end = Date().addingTimeInterval(seconds)
    for try await snapshot in RegistrySystemPowerSource().snapshots() {
        print(balanceLine(snapshot))
        if Date() >= end { break }
    }
}

/// Raw keys, not aligned. This is what Tools/sync-check records.
func logSMC(seconds: Double) throws {
    let smc = try SMCReader()
    let end = Date().addingTimeInterval(seconds)
    setvbuf(stdout, nil, _IOLBF, 0)
    print("epoch,pstr,pdtr,amps,volts")
    while Date() < end {
        let now = Date().timeIntervalSince1970
        print(String(
            format: "%.3f,%.3f,%.3f,%.0f,%.0f", now,
            smc.float("PSTR") ?? .nan, smc.float("PDTR") ?? .nan,
            smc.signed16("B0AC") ?? .nan, smc.unsigned16("B0AV") ?? .nan
        ))
        Thread.sleep(forTimeInterval: 0.125)
    }
}

/// One sample per second from the chip's own energy counters. No root.
func chip(seconds: Double, pump: PumpKind?) async throws {
    let end = Date().addingTimeInterval(seconds)
    for try await sample in IOReportPowerSource(pump: pump).samples() {
        print(String(
            format: "CPU %6.0f mW  GPU %6.0f mW  ANE %6.0f mW  memory %6.0f mW  display %5.0f mW",
            sample.cpuMilliwatts, sample.gpuMilliwatts, sample.aneMilliwatts,
            sample.memoryMilliwatts ?? 0, sample.displayMilliwatts ?? 0
        ))
        if Date() >= end { break }
    }
}

func number(after flag: String) -> Double? {
    let args = CommandLine.arguments
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return Double(args[index + 1])
}

func text(after flag: String) -> String? {
    let args = CommandLine.arguments
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}

/// What a report would say about this Mac right now.
func activity() {
    let probe = MacActivityProbe()
    _ = probe.cpuPercentSinceLastCall()
    Thread.sleep(forTimeInterval: 1)
    let cpu = probe.cpuPercentSinceLastCall().map { String(format: "%.1f %%", $0) } ?? "-"
    let idle = probe.idleSeconds()
    print("idle time:     \(idle) s  -> state \(StateClassifier.state(idleSeconds: idle, settings: .standard))")
    print("screen locked: \(probe.screenLocked())")
    print("CPU load:      \(cpu)  (last second)")
}

func describe(_ state: SyncState) -> String {
    let counts = state.counts
    return "\(state.status.title)  waiting \(counts.unsent)  sent \(counts.sent)  refused \(counts.rejected)  lost \(counts.lostUnsent)"
}

/// The real thing without the window: SMC readings -> reports -> buffer -> server.
@MainActor
func send(seconds: Double) async throws {
    guard let key = ProcessInfo.processInfo.environment["EWS_CLIENT_KEY"], !key.isEmpty else {
        throw ProbeError("Set EWS_CLIENT_KEY in the environment.")
    }
    guard let address = text(after: "--server"), let url = ServerAddress.parse(address) else {
        throw ProbeError("Give --server with an address, for example http://127.0.0.1:8000")
    }
    let folder = text(after: "--files").map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.temporaryDirectory.appendingPathComponent("ewsprobe-\(UUID().uuidString)", isDirectory: true)
    print("files in \(folder.path)")
    let overrides = LocalOverrides(
        reportIntervalSeconds: number(after: "--report-interval").map(Int.init),
        pingIntervalSeconds: number(after: "--ping-interval").map(Int.init)
    )
    let service = ReportingService(files: ClientFiles(directory: folder), onChange: { print("  \(describe($0))") })
    try service.start(baseURL: url, key: key, overrides: overrides, deviceName: text(after: "--device-name"))
    let end = Date().addingTimeInterval(seconds)
    for try await snapshot in RegistrySystemPowerSource().snapshots() {
        service.feed(snapshot)
        if Date() >= end { break }
    }
    service.willSleep()  // like closing the lid: the last part becomes a short report
    try await Task.sleep(for: .seconds(8))
    service.stop()
}

struct ProbeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

do {
    if let seconds = number(after: "--watch") {
        try await watch(seconds: seconds)
        exit(0)
    }
    if CommandLine.arguments.contains("--activity") {
        activity()
        exit(0)
    }
    if let seconds = number(after: "--send") {
        try await send(seconds: seconds)
        exit(0)
    }
    if let seconds = number(after: "--chip") {
        try await chip(seconds: seconds, pump: nil)
        exit(0)
    }
    if let seconds = number(after: "--chip-pump") {
        try await chip(seconds: seconds, pump: .sudo)
        exit(0)
    }
    if let seconds = number(after: "--chip-dialog") {
        try await chip(seconds: seconds, pump: .passwordDialog)
        exit(0)
    }
    if let seconds = number(after: "--smc-log") {
        try logSMC(seconds: seconds)
        exit(0)
    }
    guard CommandLine.arguments.dropFirst().first == "--system" else {
        let samples = try load()
        samples.enumerated().forEach { print(line($0 + 1, $1)) }
        exit(0)
    }
    describe(try SystemPowerReader().readNext()).forEach { print($0) }
} catch {
    print("ewsprobe: \(error.localizedDescription)")
    exit(1)
}
