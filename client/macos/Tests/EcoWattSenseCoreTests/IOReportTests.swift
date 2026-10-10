import Foundation
import Testing
@testable import EcoWattSenseCore

// MARK: - Channels to counters

private func channel(_ name: String, _ unit: String, _ value: Int64) -> EnergyChannel {
    EnergyChannel(name: name, unit: unit, value: value)
}

@Test func theChannelsAreAddedUpPerPartOfTheChip() throws {
    // Names and values from a real reading (MacBook Pro M4 Pro).
    let counters = try #require(EnergyCounters(channels: [
        channel("CPU Energy", "mJ", 6010),
        channel("GPU Energy", "nJ", 147_439_482),
        channel("ANE", "mJ", 0),
        channel("DRAM", "mJ", 587),
        channel("DCS", "mJ", 2065),
        channel("AMCC", "mJ", 1182),
        channel("DISP", "mJ", 293),
        channel("DISPEXT", "mJ", 3),
        channel("PCIe Port 0 Energy", "uJ", 0),
        channel("PACC0_CPU", "mJ", 5484),
    ]))
    #expect(counters.cpu == 6010)
    #expect(abs(counters.gpu - 147.439482) < 0.0001)   // nJ to mJ
    #expect(counters.memory == 587 + 2065 + 1182)
    #expect(counters.display == 296)
}

@Test func theCoresAreNotCountedTwice() throws {
    // "CPU Energy" is already the sum of the cores. Per core channels are ignored.
    let counters = try #require(EnergyCounters(channels: [
        channel("CPU Energy", "mJ", 100),
        channel("PACC0_CPU0", "mJ", 60),
        channel("EACC_CPU0", "mJ", 40),
    ]))
    #expect(counters.cpu == 100)
}

@Test func withoutACpuChannelItIsNotAMacWeKnow() {
    #expect(EnergyCounters(channels: [channel("GPU Energy", "nJ", 1)]) == nil)
}

@Test func aChannelWithAnUnknownUnitIsSkipped() throws {
    let counters = try #require(EnergyCounters(channels: [
        channel("CPU Energy", "mJ", 10),
        channel("DRAM", "kWh", 999),
    ]))
    #expect(counters.memory == 0)
}

// MARK: - Counters to one sample per second

private func counters(cpu: Double, gpu: Double = 0, memory: Double = 0) -> EnergyCounters {
    var result = EnergyCounters()
    result.cpu = cpu
    result.gpu = gpu
    result.memory = memory
    return result
}

private func time(_ seconds: Double) -> Date {
    Date(timeIntervalSince1970: 1_000_000 + seconds)
}

/// A counter that moves every 0.4 s by `step` mJ, polled every 0.125 s, like the real one.
private func runningCounter(from first: Double, step: Double, seconds: Double, startingAt start: Double, into sampler: inout EnergySampler) -> [PowerSample] {
    var samples: [PowerSample] = []
    var moment = start
    while moment <= start + seconds {
        let renewals = (moment - start) / 0.4
        let cpu = first + step * renewals.rounded(.down)
        if let sample = sampler.ingest(counters(cpu: cpu, gpu: 100, memory: 400), at: time(moment)) { samples.append(sample) }
        moment += 0.125
    }
    return samples
}

@Test func theFirstReadingGivesNoSample() {
    var sampler = EnergySampler()
    #expect(sampler.ingest(counters(cpu: 1000), at: time(0)) == nil)
}

@Test func aRunningCounterGivesOneSamplePerSecond() {
    var sampler = EnergySampler()
    let samples = runningCounter(from: 1000, step: 2000, seconds: 10, startingAt: 0, into: &sampler)
    #expect((8...10).contains(samples.count))
    // 2000 mJ per 0.4 s is 5 W. Each window holds 2 or 3 renewals.
    for sample in samples {
        #expect(sample.cpuMilliwatts > 3500 && sample.cpuMilliwatts < 7000)
        #expect(sample.elapsedSeconds >= 1.0)
    }
}

@Test func theSampleHoldsTheEnergyOfItsWindow() {
    var sampler = EnergySampler()
    _ = sampler.ingest(counters(cpu: 0), at: time(0))
    _ = sampler.ingest(counters(cpu: 1000), at: time(0.4))      // starts a new window here
    let sample = sampler.ingest(counters(cpu: 3000, gpu: 100, memory: 400), at: time(1.5))
    #expect(sample?.cpuMillijoules == 2000)
    #expect(sample?.gpuMillijoules == 100)
    #expect(sample?.memoryMillijoules == 400)
    #expect(abs((sample?.elapsedSeconds ?? 0) - 1.1) < 0.0001)
}

@Test func aCounterThatGoesBackCountsAsZero() {
    var sampler = EnergySampler()
    var samples = runningCounter(from: 5000, step: 100, seconds: 3, startingAt: 0, into: &sampler)
    #expect(!samples.isEmpty)
    samples = [sampler.ingest(counters(cpu: 10), at: time(5.0))].compactMap { $0 }
    // Zero energy in the window is not a sample.
    #expect(samples.isEmpty)
}

@Test func aLongGapGivesNoSampleAndStartsAgain() {
    var sampler = EnergySampler()
    _ = runningCounter(from: 0, step: 2000, seconds: 3, startingAt: 0, into: &sampler)
    // The Mac slept for a minute: not one average over 60 s.
    #expect(sampler.ingest(counters(cpu: 600_000), at: time(63)) == nil)
}

@Test func aFrozenCounterGivesNoSamples() {
    var sampler = EnergySampler()
    _ = runningCounter(from: 0, step: 2000, seconds: 3, startingAt: 0, into: &sampler)
    var frozen: [PowerSample] = []
    var moment = 3.1
    while moment < 20 {
        // The CPU counter stands still. The GPU counter still moves.
        let sample = sampler.ingest(counters(cpu: 14_000, gpu: moment * 100), at: time(moment))
        // A window that starts while the counter still ran may hold its last renewal. Later ones are empty.
        if let sample, moment > 5.0 { frozen.append(sample) }
        moment += 0.125
    }
    #expect(frozen.isEmpty)
}

@Test func theCatchUpJumpAfterAFreezeIsNotASample() {
    var sampler = EnergySampler()
    _ = runningCounter(from: 0, step: 2000, seconds: 3, startingAt: 0, into: &sampler)
    var moment = 3.1
    while moment < 60 {                                                  // frozen for a minute
        _ = sampler.ingest(counters(cpu: 14_000), at: time(moment))
        moment += 0.125
    }
    // The counter is refreshed: it jumps by the energy of the whole minute (5 W for 60 s = 300 J).
    let jump = sampler.ingest(counters(cpu: 314_000), at: time(60.0))
    #expect(jump == nil)
    // After that it runs normally again, and the samples are normal.
    let after = runningCounter(from: 314_000, step: 2000, seconds: 5, startingAt: 60.1, into: &sampler)
    #expect(!after.isEmpty)
    for sample in after { #expect(sample.cpuMilliwatts < 10_000) }
}

// MARK: - The real counters of this Mac

/// Runs on every Apple Silicon Mac. Not a fixed value, only a sanity check.
/// The CPU, memory and display counters are NOT checked for growth: on macOS 27 they
/// move only while powermetrics runs (measured: they moved for the 3 s it ran and stood
/// still for 11 minutes). The GPU counter moves by itself.
@Test func theRealCountersCanBeRead() async throws {
    let reader = try IOReportReader()
    let first = try #require(reader.read())
    try await Task.sleep(nanoseconds: 500_000_000)
    let second = try #require(reader.read())
    #expect(first.cpu > 0)
    #expect(second.cpu >= first.cpu)
    #expect(second.gpu > first.gpu)
}

// MARK: - Replay of real recordings

private func rows(_ name: String) throws -> [[String: String]] {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures")
    )
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
    let header = lines[0].split(separator: ",").map(String.init)
    return lines.dropFirst().map { line in
        Dictionary(uniqueKeysWithValues: zip(header, line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)))
    }
}

private func readings(_ name: String) throws -> [(time: Date, counters: EnergyCounters)] {
    try rows(name).compactMap { row in
        guard let epoch = Double(row["epoch"] ?? "") else { return nil }
        var counters = EnergyCounters()
        counters.cpu = Double(row["CPU_Energy"] ?? "") ?? 0
        counters.gpu = Double(row["GPU_Energy"] ?? "") ?? 0
        counters.ane = Double(row["ANE"] ?? "") ?? 0
        counters.memory = ["DRAM", "DCS", "AMCC"].map { Double(row[$0] ?? "") ?? 0 }.reduce(0, +)
        counters.display = ["DISP", "DISPEXT"].map { Double(row[$0] ?? "") ?? 0 }.reduce(0, +)
        return (Date(timeIntervalSince1970: epoch), counters)
    }
}

@Test func theSamplerKeepsAllTheEnergyOfARealRecording() throws {
    // 76 s of IOReport readings, 8 times a second. The sum of the one second samples must be the
    // energy the counters gained over the same time.
    let readings = try readings("ioreport-vs-powermetrics-io-mac16-8")
    var sampler = EnergySampler()
    var total = 0.0
    var firstAnchor: EnergyCounters?
    var lastCounters = EnergyCounters()
    for reading in readings {
        guard let sample = sampler.ingest(reading.counters, at: reading.time) else { continue }
        if firstAnchor == nil { firstAnchor = reading.counters }
        total += sample.cpuMillijoules
        lastCounters = reading.counters
    }
    let sampleCount = readings.count
    #expect(sampleCount > 500)
    // The first second or so is spent finding the rhythm of the counter, so a little is missing at the start.
    let gained = lastCounters.cpu - (readings.first?.counters.cpu ?? 0)
    #expect(abs(total - gained) / gained < 0.03)
}

@Test func ioReportAgreesWithPowermetricsOnARealRecording() throws {
    // powermetrics (root) and IOReport (no root) at the same time, the CPU load jumping between 0 and 8 cores.
    // Over the whole recording the CPU energy is the same within 2%.
    let readings = try readings("ioreport-vs-powermetrics-io-mac16-8")
    let pm = try rows("ioreport-vs-powermetrics-pm-mac16-8")
    let pmTotal = pm.compactMap { Double($0["cpu_mj"] ?? "") }.reduce(0, +)
    let arrivals = pm.compactMap { Double($0["recv_epoch"] ?? "") }
    let start = (arrivals.first ?? 0) - 1.0
    let end = arrivals.last ?? 0

    func cumulative(at moment: Double) -> Double {
        let after = readings.firstIndex { $0.time.timeIntervalSince1970 >= moment } ?? readings.count - 1
        let before = max(after - 1, 0)
        let a = readings[before], b = readings[after]
        let span = b.time.timeIntervalSince(a.time)
        guard span > 0 else { return b.counters.cpu }
        let fraction = (moment - a.time.timeIntervalSince1970) / span
        return a.counters.cpu + (b.counters.cpu - a.counters.cpu) * fraction
    }
    // IOReport readings are about 0.15 s late, so look 0.15 s later.
    let ioTotal = cumulative(at: end + 0.15 - 0.03) - cumulative(at: start + 0.15 - 0.03)
    #expect(abs(ioTotal - pmTotal) / pmTotal < 0.02)
}

/// "Rest of the Mac" for every second, from whole Mac power and the chip samples.
private func restSpread(matched: Bool) throws -> Double {
    enum Event { case energy(Date, EnergyCounters), smc(SMCReading) }
    var events: [(Date, Event)] = try readings("ioreport-vs-smc-io-mac16-8").map { ($0.time, .energy($0.time, $0.counters)) }
    for row in try rows("ioreport-vs-smc-smc-mac16-8") {
        guard let epoch = Double(row["epoch"] ?? ""), let pstr = Double(row["pstr"] ?? "") else { continue }
        let reading = SMCReading(
            systemWatts: pstr, adapterWatts: Double(row["pdtr"] ?? ""),
            batteryMillivolts: Double(row["volts"] ?? ""), batteryMilliamps: Double(row["amps"] ?? ""),
            date: Date(timeIntervalSince1970: epoch)
        )
        events.append((reading.date, .smc(reading)))
    }
    events.sort { $0.0 < $1.0 }

    var sampler = EnergySampler()
    var aligner = TickAligner()
    var matcher = ChipMatcher()
    var newest: PowerSample?
    var rest: [Double] = []
    for (_, event) in events {
        switch event {
        case .energy(let time, let counters):
            guard let sample = sampler.ingest(counters, at: time) else { continue }
            matcher.add(sample, arrivedAt: time, arrivalDelay: 0)
            newest = sample
        case .smc(let reading):
            guard let live = aligner.ingest(reading), let date = live.date else { continue }
            guard let chips = matched ? matcher.match(date) : newest else { continue }
            rest.append((live.systemWatts ?? 0) - chips.totalMilliwatts / 1000)
        }
    }
    let mean = rest.reduce(0, +) / Double(rest.count)
    return (rest.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(rest.count - 1)).squareRoot()
}

@Test func matchingTheSameSecondIsNotWorseThanTheNewestSampleWithTheChipCounters() throws {
    // The SMC is 0.9 s late, so the newest one second sample of the chip counters is close to
    // the matching one, and matching by time is at least as good. For powermetrics, whose time
    // frame is different, it matters much more (see SynchronizationTests).
    let newest = try restSpread(matched: false)
    let matched = try restSpread(matched: true)
    #expect(matched <= newest + 0.01)
    // Measured 4.65 W matched and 5.09 W newest. Without the 0.9 s correction it was 6 to 8 W.
    #expect(matched < 5.0)
}

// MARK: - The counter that only moves while powermetrics runs (real recording)

@Test func aRealFreezeAndCatchUpGivesNoWrongSample() throws {
    // 45 s with the CPU counter frozen, then powermetrics runs for 3.3 s, then 2 minutes
    // frozen again. At the start of powermetrics the counter jumped by 1775 J at once.
    let readings = try readings("ioreport-wake-io-mac16-8")
    let started = try String(
        contentsOf: #require(Bundle.module.url(forResource: "ioreport-wake-powermetrics-start", withExtension: "txt", subdirectory: "Fixtures")),
        encoding: .utf8
    ).trimmingCharacters(in: .whitespacesAndNewlines)
    let powermetricsStart = Date(timeIntervalSince1970: try #require(Double(started)))

    var sampler = EnergySampler()
    var samples: [(time: Date, sample: PowerSample)] = []
    for reading in readings {
        if let sample = sampler.ingest(reading.counters, at: reading.time) { samples.append((reading.time, sample)) }
    }

    // Nothing from the frozen minute before powermetrics ran.
    #expect(samples.allSatisfy { $0.time >= powermetricsStart })
    // And no sample with an impossible power. The catch-up jump alone would have been 1775 W.
    #expect(samples.allSatisfy { $0.sample.cpuMilliwatts < 60_000 })
    // After powermetrics ended the counter stood still again: no samples for the last two minutes.
    #expect(samples.allSatisfy { $0.time < powermetricsStart.addingTimeInterval(10) })
}
