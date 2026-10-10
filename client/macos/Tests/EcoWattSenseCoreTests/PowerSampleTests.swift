import Testing
@testable import EcoWattSenseCore

@Test func totalIsSumOfParts() {
    let sample = PowerSample(
        intervalSeconds: 1, cpuMilliwatts: 1500, gpuMilliwatts: 200, aneMilliwatts: 0
    )
    #expect(sample.totalMilliwatts == 1700)
}

@Test func energyIsPowerTimesInterval() {
    // 2000 mW for 300 s = 600000 mJ = 600000000 uJ
    let sample = PowerSample(
        intervalSeconds: 300, cpuMilliwatts: 2000, gpuMilliwatts: 0, aneMilliwatts: 0
    )
    #expect(sample.energyMicrojoules == 600_000_000)
}
