import EcoWattSenseCore
import Foundation

enum Format {
    /// 3347 mW -> "3.35 W"
    static func watts(_ milliwatts: Double) -> String {
        String(format: "%.2f W", milliwatts / 1000)
    }

    /// 2.01 -> "2.0 p", 250 -> "£2.50"
    static func pence(_ pence: Double) -> String {
        guard pence >= 100 else { return String(format: "%.1f p", pence) }
        return String(format: "£%.2f", pence / 100)
    }

    /// 25.0 -> "25", 0.2 -> "0.2", 0.207 -> "0.207": no zeros at the end.
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)))
    }

    /// 192 -> "3 h 12 min", 45 -> "45 min"
    static func duration(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    /// Two short lines for the "From the wall" card.
    static func powerSource(_ snapshot: SystemPowerSnapshot) -> String {
        switch snapshot.state {
        case .battery:
            let left = snapshot.minutesRemaining.map { ", \(duration(minutes: $0)) left" } ?? ""
            return "On battery, \(snapshot.batteryPercent)%\(left)\n"
                + "The battery gives \(watts(abs(snapshot.batteryMilliwatts)))"
        case .charging:
            let full = snapshot.minutesToFull.map { ", full in \(duration(minutes: $0))" } ?? ""
            return "Charging, \(snapshot.batteryPercent)%\(full)\n"
                + "\(watts(snapshot.batteryMilliwatts)) goes into the battery"
        case .pluggedIn:
            return "Plugged in, \(snapshot.batteryPercent)%\n"
                + "The battery is not charging"
        }
    }
}
