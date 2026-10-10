import Foundation

/// Runs Apple's `/usr/bin/powermetrics`. It needs root.
/// We wrap the Apple tool on purpose: on macOS 27 the IOReport energy counters
/// need an Apple-only entitlement that our own binary cannot get.
public enum PowerMetricsRunner {
    public static let executable = URL(fileURLWithPath: "/usr/bin/powermetrics")

    /// `sampleCount` nil means "keep sending samples until stopped".
    public static func arguments(sampleCount: Int?, intervalMilliseconds: Int) -> [String] {
        let base = [
            "--samplers", "cpu_power,gpu_power,ane_power",
            "--format", "plist",
            "-i", String(intervalMilliseconds),
        ]
        guard let sampleCount else { return base }
        return base + ["-n", String(sampleCount)]
    }

    public static func run(
        sampleCount: Int,
        intervalMilliseconds: Int = 1000
    ) throws -> [PowerSample] {
        guard geteuid() == 0 else { throw PowerMetricsError.needsRoot }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments(
            sampleCount: sampleCount, intervalMilliseconds: intervalMilliseconds
        )
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = String(
                decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self
            )
            throw PowerMetricsError.powermetricsFailed(
                status: process.terminationStatus, message: message
            )
        }
        return try PowerMetricsParser.parseStream(data)
    }
}
