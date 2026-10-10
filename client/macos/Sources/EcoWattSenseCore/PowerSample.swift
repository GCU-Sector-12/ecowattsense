import Foundation

/// One hardware power reading. Values are averages over `intervalSeconds`.
/// Source: `powermetrics`, so `energy_source` on the server is "measured".
public struct PowerSample: Equatable, Sendable {
    public let intervalSeconds: Double
    public let cpuMilliwatts: Double
    public let gpuMilliwatts: Double
    public let aneMilliwatts: Double

    public init(
        intervalSeconds: Double,
        cpuMilliwatts: Double,
        gpuMilliwatts: Double,
        aneMilliwatts: Double
    ) {
        self.intervalSeconds = intervalSeconds
        self.cpuMilliwatts = cpuMilliwatts
        self.gpuMilliwatts = gpuMilliwatts
        self.aneMilliwatts = aneMilliwatts
    }

    public var totalMilliwatts: Double {
        cpuMilliwatts + gpuMilliwatts + aneMilliwatts
    }

    /// Energy in microjoules (the unit in the shared report schema).
    /// mW * s = mJ, and 1 mJ = 1000 uJ.
    public var energyMicrojoules: Int64 {
        Int64((totalMilliwatts * intervalSeconds * 1000).rounded())
    }
}
