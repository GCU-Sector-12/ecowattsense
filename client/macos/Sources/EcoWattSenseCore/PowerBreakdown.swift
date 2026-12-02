import Foundation

/// Splits the power of the Mac into the parts we can measure and the rest.
///
/// CPU, GPU, Neural Engine, memory and the display engine come from the chip's
/// energy counters (measured). The whole Mac comes from the SMC (measured).
/// The rest is the difference: the display panel and its backlight, storage,
/// wireless, fans, charging electronics, conversion losses and more.
/// It is derived, not measured on its own.
public struct PowerBreakdown: Equatable, Sendable {
    public let cpuMilliwatts: Double
    public let gpuMilliwatts: Double
    public let aneMilliwatts: Double
    /// nil when the source of the chip numbers does not know it.
    public let memoryMilliwatts: Double?
    public let displayMilliwatts: Double?
    /// nil when the whole Mac reading is not available.
    public let restMilliwatts: Double?
    public let totalMilliwatts: Double

    public init(chips: PowerSample, wholeMacMilliwatts: Double?) {
        cpuMilliwatts = chips.cpuMilliwatts
        gpuMilliwatts = chips.gpuMilliwatts
        aneMilliwatts = chips.aneMilliwatts
        memoryMilliwatts = chips.memoryMilliwatts
        displayMilliwatts = chips.displayMilliwatts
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
