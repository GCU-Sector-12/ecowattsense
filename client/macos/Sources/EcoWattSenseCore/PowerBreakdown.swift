import Foundation

/// Splits the power of the Mac into the parts we can measure and the rest.
///
/// CPU, GPU and Neural Engine come from `powermetrics` (measured).
/// The whole Mac comes from the battery controller (measured).
/// The rest is the difference: display, memory, storage, wireless, fans,
/// charging electronics and more. It is derived, not measured on its own.
public struct PowerBreakdown: Equatable, Sendable {
    public let cpuMilliwatts: Double
    public let gpuMilliwatts: Double
    public let aneMilliwatts: Double
    /// nil when the whole Mac reading is not available.
    public let restMilliwatts: Double?
    public let totalMilliwatts: Double

    public init(chips: PowerSample, wholeMacMilliwatts: Double?) {
        cpuMilliwatts = chips.cpuMilliwatts
        gpuMilliwatts = chips.gpuMilliwatts
        aneMilliwatts = chips.aneMilliwatts
        restMilliwatts = wholeMacMilliwatts.map { max(0, $0 - chips.totalMilliwatts) }
        // The two readings are taken at slightly different moments, so the chips
        // can briefly look bigger than the whole. The total never goes below the chips.
        totalMilliwatts = max(wholeMacMilliwatts ?? 0, chips.totalMilliwatts)
    }

    /// Share of the total from 0 to 1, for a bar.
    public func share(of milliwatts: Double) -> Double {
        guard totalMilliwatts > 0 else { return 0 }
        return min(1, milliwatts / totalMilliwatts)
    }
}
