import Foundation

/// One hardware power reading from `powermetrics`.
/// The hardware reports energy in millijoules over `elapsedSeconds`.
/// We keep that as it is. Power in mW is derived from it.
/// Source is hardware, so `energy_source` on the server is "measured".
public struct PowerSample: Equatable, Sendable {
    public let elapsedSeconds: Double
    public let cpuMillijoules: Double
    public let gpuMillijoules: Double
    public let aneMillijoules: Double

    public init(
        elapsedSeconds: Double,
        cpuMillijoules: Double,
        gpuMillijoules: Double,
        aneMillijoules: Double
    ) {
        self.elapsedSeconds = elapsedSeconds
        self.cpuMillijoules = cpuMillijoules
        self.gpuMillijoules = gpuMillijoules
        self.aneMillijoules = aneMillijoules
    }

    public var totalMillijoules: Double {
        cpuMillijoules + gpuMillijoules + aneMillijoules
    }

    /// Energy in microjoules (the unit in the shared report schema).
    public var energyMicrojoules: Int64 {
        Int64((totalMillijoules * 1000).rounded())
    }

    public var cpuMilliwatts: Double { perSecond(cpuMillijoules) }
    public var gpuMilliwatts: Double { perSecond(gpuMillijoules) }
    public var aneMilliwatts: Double { perSecond(aneMillijoules) }
    public var totalMilliwatts: Double { perSecond(totalMillijoules) }

    /// mJ divided by seconds is mW.
    private func perSecond(_ millijoules: Double) -> Double {
        guard elapsedSeconds > 0 else { return 0 }
        return millijoules / elapsedSeconds
    }
}
