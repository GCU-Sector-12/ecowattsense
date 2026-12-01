import Foundation

/// Where the Mac gets its power right now.
public enum PowerSourceState: String, Equatable, Sendable {
    /// Adapter not connected. The battery runs the Mac.
    case battery
    /// Adapter connected and the battery is charging.
    case charging
    /// Adapter connected, battery not charging (full, or a charge limit).
    case pluggedIn
}

/// Power of the WHOLE Mac, read from the battery controller (no root needed).
/// Not the same as `PowerSample`, which only has CPU, GPU and Neural Engine.
public struct SystemPowerSnapshot: Equatable, Sendable {
    public let state: PowerSourceState
    /// Everything the Mac uses: chips, display, memory, storage, wireless, fan.
    public let systemLoadMilliwatts: Double
    /// Battery pack power. Negative: the battery gives power. Positive: it charges.
    public let batteryMilliwatts: Double
    /// DC power the adapter delivers into the Mac. 0 on battery.
    public let adapterInputMilliwatts: Double
    /// Power the adapter itself loses. Added to the adapter input for the wall estimate.
    public let adapterLossMilliwatts: Double
    public let batteryPercent: Int
    /// Rated power of the connected adapter, if known.
    public let adapterRatedWatts: Int?
    /// Minutes of battery left, only on battery and only if the Mac knows.
    public let minutesRemaining: Int?
    /// Minutes until the battery is full, only while charging.
    public let minutesToFull: Int?
    /// When the reading was taken.
    public let date: Date

    public init(
        state: PowerSourceState,
        systemLoadMilliwatts: Double,
        batteryMilliwatts: Double,
        adapterInputMilliwatts: Double,
        adapterLossMilliwatts: Double,
        batteryPercent: Int,
        adapterRatedWatts: Int? = nil,
        minutesRemaining: Int? = nil,
        minutesToFull: Int? = nil,
        date: Date = Date()
    ) {
        self.state = state
        self.systemLoadMilliwatts = systemLoadMilliwatts
        self.batteryMilliwatts = batteryMilliwatts
        self.adapterInputMilliwatts = adapterInputMilliwatts
        self.adapterLossMilliwatts = adapterLossMilliwatts
        self.batteryPercent = batteryPercent
        self.adapterRatedWatts = adapterRatedWatts
        self.minutesRemaining = minutesRemaining
        self.minutesToFull = minutesToFull
        self.date = date
    }

    /// Estimate of what the Mac takes from the wall socket. 0 on battery.
    /// A Mac cannot measure AC power itself. This is the adapter output
    /// plus the adapter's own loss.
    public var wallEstimateMilliwatts: Double {
        guard state != .battery else { return 0 }
        return adapterInputMilliwatts + adapterLossMilliwatts
    }

    /// The power that costs money: the wall estimate when plugged in,
    /// otherwise what the Mac uses (that is what the battery will need to get back).
    public var billableMilliwatts: Double {
        state == .battery ? systemLoadMilliwatts : wallEstimateMilliwatts
    }
}
