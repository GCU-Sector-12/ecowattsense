import Foundation
import Testing
@testable import EcoWattSenseCore

private func fixture() throws -> Data {
    let url = try #require(
        Bundle.module.url(
            forResource: "powermetrics-mac16-8", withExtension: "plist", subdirectory: "Fixtures"
        )
    )
    return try Data(contentsOf: url)
}

@Test func parsesAllSamplesFromRealCapture() throws {
    let samples = try PowerMetricsParser.parseStream(try fixture())
    #expect(samples.count == 3)
}

@Test func readsCpuEnergyAndElapsedTime() throws {
    let first = try PowerMetricsParser.parseStream(try fixture())[0]
    #expect(first.cpuMillijoules == 3037)
    #expect(abs(first.elapsedSeconds - 1.0171) < 0.001)
}

@Test func readsGpuEnergyFromGpuDictionary() throws {
    // In sample 3 processor.gpu_energy is 0, but gpu.gpu_energy is 98.
    let third = try PowerMetricsParser.parseStream(try fixture())[2]
    #expect(third.gpuMillijoules == 98)
}

@Test func totalIgnoresCombinedPower() throws {
    // combined_power in sample 3 is 2873.67 mW and leaves out the GPU.
    let third = try PowerMetricsParser.parseStream(try fixture())[2]
    #expect(third.totalMilliwatts > 2873.67 + 90)
}

@Test func emptyInputThrows() {
    #expect(throws: PowerMetricsError.noSamples) {
        try PowerMetricsParser.parseStream(Data())
    }
}

@Test func onlySeparatorsThrows() {
    #expect(throws: PowerMetricsError.noSamples) {
        try PowerMetricsParser.parseStream(Data([0, 10, 0]))
    }
}

@Test func garbageThrowsWithSampleIndex() {
    #expect(throws: PowerMetricsError.invalidSample(index: 0)) {
        try PowerMetricsParser.parseStream(Data("not a plist".utf8))
    }
}

@Test func runnerArgumentsAreFixed() {
    let args = PowerMetricsRunner.arguments(sampleCount: 2, intervalMilliseconds: 500)
    #expect(args == [
        "--samplers", "cpu_power,gpu_power,ane_power",
        "--format", "plist", "-i", "500", "-n", "2",
    ])
}
