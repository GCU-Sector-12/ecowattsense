import Foundation

public enum EnergyCost {
    /// Cost in pence of drawing `watts` for `hours` at the given price.
    /// 3.35 W for 24 h is 0.0804 kWh, which is 2.01 p at 25 p per kWh.
    public static func pence(
        watts: Double,
        hours: Double,
        pencePerKilowattHour: Double
    ) -> Double {
        watts / 1000 * hours * pencePerKilowattHour
    }
}
