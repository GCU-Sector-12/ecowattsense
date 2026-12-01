import Testing
@testable import EcoWattSenseCore

@Test func costOfOneKilowattHour() {
    #expect(EnergyCost.pence(watts: 1000, hours: 1, pencePerKilowattHour: 25) == 25)
}

@Test func costPerDayAtSmallPower() {
    let pence = EnergyCost.pence(watts: 3.35, hours: 24, pencePerKilowattHour: 25)
    #expect(abs(pence - 2.01) < 0.001)
}

@Test func freeElectricityCostsNothing() {
    #expect(EnergyCost.pence(watts: 500, hours: 24, pencePerKilowattHour: 0) == 0)
}
