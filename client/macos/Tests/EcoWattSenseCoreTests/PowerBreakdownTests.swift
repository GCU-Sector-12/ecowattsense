import Testing
@testable import EcoWattSenseCore

private let chips = PowerSample(
    elapsedSeconds: 1, cpuMillijoules: 3000, gpuMillijoules: 200, aneMillijoules: 0
)

@Test func restIsWholeMacMinusChips() {
    let breakdown = PowerBreakdown(chips: chips, wholeMacMilliwatts: 21000)
    #expect(breakdown.restMilliwatts == 17800)
    #expect(breakdown.totalMilliwatts == 21000)
}

@Test func restNeverGoesBelowZero() {
    // The two readings come at slightly different moments.
    let breakdown = PowerBreakdown(chips: chips, wholeMacMilliwatts: 3000)
    #expect(breakdown.restMilliwatts == 0)
    #expect(breakdown.totalMilliwatts == 3200)
}

@Test func withoutWholeMacThereIsNoRest() {
    let breakdown = PowerBreakdown(chips: chips, wholeMacMilliwatts: nil)
    #expect(breakdown.restMilliwatts == nil)
    #expect(breakdown.totalMilliwatts == 3200)
}

@Test func shareIsPartOfTheTotal() {
    let breakdown = PowerBreakdown(chips: chips, wholeMacMilliwatts: 12800)
    #expect(breakdown.share(of: 3200) == 0.25)
    #expect(breakdown.share(of: 99999) == 1)
}
