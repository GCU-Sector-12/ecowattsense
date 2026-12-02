import Testing
@testable import EcoWattSenseCore

@Test func totalIsSumOfParts() {
    let sample = PowerSample(
        elapsedSeconds: 1, cpuMillijoules: 1500, gpuMillijoules: 200, aneMillijoules: 10
    )
    #expect(sample.totalMillijoules == 1710)
}

@Test func energyIsConvertedToMicrojoules() {
    let sample = PowerSample(
        elapsedSeconds: 300, cpuMillijoules: 600_000, gpuMillijoules: 0, aneMillijoules: 0
    )
    #expect(sample.energyMicrojoules == 600_000_000)
}

@Test func powerIsEnergyDividedByTime() {
    // 3000 mJ in 2 s is 1500 mW
    let sample = PowerSample(
        elapsedSeconds: 2, cpuMillijoules: 3000, gpuMillijoules: 0, aneMillijoules: 0
    )
    #expect(sample.cpuMilliwatts == 1500)
    #expect(sample.totalMilliwatts == 1500)
}

@Test func zeroElapsedTimeGivesZeroPower() {
    let sample = PowerSample(
        elapsedSeconds: 0, cpuMillijoules: 3000, gpuMillijoules: 0, aneMillijoules: 0
    )
    #expect(sample.totalMilliwatts == 0)
}
