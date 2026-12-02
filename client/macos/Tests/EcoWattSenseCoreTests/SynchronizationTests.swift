import Foundation
import Testing
@testable import EcoWattSenseCore

// Replays a real recording: 72 seconds on a MacBook Pro (M4 Pro), the SMC polled 8 times
// a second and powermetrics streamed at the same time, while the CPU load jumped
// between 0 and 8 busy cores. Tools/sync-check made the files.

private struct Recording {
    var smc: [SMCReading] = []
    /// powermetrics samples with the moment they arrived.
    var chips: [(sample: PowerSample, arrivedAt: Date)] = []
}

private func loadCSV(_ name: String) throws -> [[String: String]] {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures")
    )
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
    let header = lines[0].split(separator: ",").map(String.init)
    return lines.dropFirst().map { line in
        Dictionary(uniqueKeysWithValues: zip(header, line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)))
    }
}

private func recording() throws -> Recording {
    var result = Recording()
    for row in try loadCSV("sync-smc-mac16-8") {
        guard let time = Double(row["epoch"] ?? ""), let pstr = Double(row["pstr"] ?? "") else { continue }
        result.smc.append(SMCReading(
            systemWatts: pstr, adapterWatts: Double(row["pdtr"] ?? ""),
            batteryMillivolts: Double(row["volts"] ?? ""), batteryMilliamps: Double(row["amps"] ?? ""),
            date: Date(timeIntervalSince1970: time)
        ))
    }
    for row in try loadCSV("sync-powermetrics-mac16-8") {
        guard let arrived = Double(row["recv_epoch"] ?? ""),
              let elapsed = Double(row["elapsed_ns"] ?? ""),
              let cpu = Double(row["cpu_mj"] ?? ""), let gpu = Double(row["gpu_mj"] ?? ""),
              let ane = Double(row["ane_mj"] ?? "") else { continue }
        let sample = PowerSample(
            elapsedSeconds: elapsed / 1e9, cpuMillijoules: cpu, gpuMillijoules: gpu, aneMillijoules: ane
        )
        result.chips.append((sample, Date(timeIntervalSince1970: arrived)))
    }
    return result
}

private func standardDeviation(_ values: [Double]) -> Double {
    let mean = values.reduce(0, +) / Double(values.count)
    let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count - 1)
    return variance.squareRoot()
}

/// "Rest of the Mac" for every chip sample: whole Mac minus CPU, GPU and Neural Engine, in watts.
/// The old way: the newest whole Mac reading at the moment the chip sample arrives.
private func restWithNewestReading(_ recording: Recording) -> [Double] {
    var aligner = TickAligner()
    var newest: LiveReadings?
    var rest: [Double] = []
    var chips = recording.chips[...]
    for reading in recording.smc {
        // Chip samples that arrived before this poll are paired first.
        while let next = chips.first, next.arrivedAt <= reading.date {
            if let newest { rest.append((newest.systemWatts ?? 0) - next.sample.totalMilliwatts / 1000) }
            chips = chips.dropFirst()
        }
        newest = aligner.ingest(reading) ?? newest
    }
    return rest
}

/// The new way: pair each whole Mac reading with the chip sample of the same second.
private func restWithMatchedSecond(_ recording: Recording) -> [Double] {
    var aligner = TickAligner()
    var matcher = ChipMatcher()
    var rest: [Double] = []
    var chips = recording.chips[...]
    for reading in recording.smc {
        while let next = chips.first, next.arrivedAt <= reading.date {
            matcher.add(next.sample, arrivedAt: next.arrivedAt, arrivalDelay: ChipMatcher.powermetricsDelay)
            chips = chips.dropFirst()
        }
        guard let live = aligner.ingest(reading), let date = live.date else { continue }
        guard let sample = matcher.match(date) else { continue }
        rest.append((live.systemWatts ?? 0) - sample.totalMilliwatts / 1000)
    }
    return rest
}

@Test func theRecordingLoads() throws {
    let recording = try recording()
    #expect(recording.smc.count > 500)
    #expect(recording.chips.count == 72)
}

@Test func matchingTheSameSecondCutsTheJitterOfTheRestByMoreThanHalf() throws {
    let recording = try recording()
    let before = standardDeviation(restWithNewestReading(recording))
    let after = standardDeviation(restWithMatchedSecond(recording))
    // Measured: about 10.4 W before and 4.5 W after.
    #expect(before > 8)
    #expect(after < 6)
    #expect(after < before * 0.6)
}

@Test func mostChipSamplesFindTheirWholeMacReading() throws {
    let rest = restWithMatchedSecond(try recording())
    // 72 samples, a few at the start and end have no partner.
    #expect(rest.count >= 60)
}

@Test func theLatencyIsInTheMeasuredRange() {
    // Two runs against the IOReport counters: 0.90 s and 0.95 s.
    #expect((0.85...1.0).contains(TickAligner.latency))
}

// MARK: - ChipMatcher alone

private func sample(_ cpuMillijoules: Double) -> PowerSample {
    PowerSample(elapsedSeconds: 1, cpuMillijoules: cpuMillijoules, gpuMillijoules: 0, aneMillijoules: 0)
}

@Test func theMatcherReturnsTheMiddleOfTheInterval() {
    var matcher = ChipMatcher()
    let arrived = Date(timeIntervalSince1970: 1000)
    let middle = matcher.add(sample(1), arrivedAt: arrived, arrivalDelay: 0.03)
    // Arrived 0.03 s after the end, the interval is 1 s long, so the middle is 0.53 s before arrival.
    #expect(abs(arrived.timeIntervalSince(middle) - 0.53) < 0.0001)
}

@Test func theMatcherPicksTheNearestSample() {
    var matcher = ChipMatcher()
    matcher.add(sample(1000), arrivedAt: Date(timeIntervalSince1970: 1001), arrivalDelay: 0.03)
    matcher.add(sample(2000), arrivedAt: Date(timeIntervalSince1970: 1002), arrivalDelay: 0.03)
    matcher.add(sample(3000), arrivedAt: Date(timeIntervalSince1970: 1003), arrivalDelay: 0.03)
    // Middles are at 1000.47, 1001.47, 1002.47.
    #expect(matcher.match(Date(timeIntervalSince1970: 1001.6))?.cpuMillijoules == 2000)
    #expect(matcher.match(Date(timeIntervalSince1970: 1002.4))?.cpuMillijoules == 3000)
}

@Test func theMatcherGivesNothingWhenNoSampleIsCloseEnough() {
    var matcher = ChipMatcher()
    matcher.add(sample(1000), arrivedAt: Date(timeIntervalSince1970: 1001), arrivalDelay: 0.03)
    #expect(matcher.match(Date(timeIntervalSince1970: 1010)) == nil)
}

@Test func theMatcherForgetsOldSamples() {
    var matcher = ChipMatcher()
    for index in 0..<20 {
        matcher.add(sample(Double(index)), arrivedAt: Date(timeIntervalSince1970: 1000 + Double(index)), arrivalDelay: 0.03)
    }
    // The first sample is long gone, even if the date is exactly its own.
    #expect(matcher.match(Date(timeIntervalSince1970: 1000 - 0.53)) == nil)
}
