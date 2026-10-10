import Foundation
import EcoWattSenseCore

// Probe CLI for the hardware power readings.
//   .build/debug/ewsprobe --system              whole Mac power and battery/adapter state (no root)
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

do {
    guard CommandLine.arguments.dropFirst().first == "--system" else {
        let samples = try load()
        samples.enumerated().forEach { print(line($0 + 1, $1)) }
        exit(0)
    }
    describe(try SystemPowerReader().read()).forEach { print($0) }
} catch {
    print("ewsprobe: \(error.localizedDescription)")
    exit(1)
}
