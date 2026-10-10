import Foundation
import EcoWattSenseCore

// Probe CLI for the hardware power reading.
//   sudo .build/debug/ewsprobe              runs powermetrics (3 samples, 1 s each)
//   .build/debug/ewsprobe --file sample.plist   parses a saved capture, no root needed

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

do {
    let samples = try load()
    samples.enumerated().forEach { print(line($0 + 1, $1)) }
} catch {
    print("ewsprobe: \(error.localizedDescription)")
    exit(1)
}
