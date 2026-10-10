import EcoWattSenseCore
import Testing
@testable import EcoWattSenseApp

@MainActor @Test func theMenuBarTitleIsTheWholeMacPower() {
    let snapshot = SystemPowerSnapshot(
        state: .battery, systemLoadMilliwatts: 17_437, batteryMilliwatts: -17_437,
        adapterInputMilliwatts: 0, adapterLossMilliwatts: 0, batteryPercent: 80
    )
    #expect(StatusItemController.title(for: snapshot) == "17.4 W")
}

@MainActor @Test func beforeTheFirstReadingTheTitleShowsDashes() {
    #expect(StatusItemController.title(for: nil) == "-- W")
}
