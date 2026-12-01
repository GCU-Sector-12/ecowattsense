import Foundation

public enum SystemPowerError: Error, Equatable, LocalizedError {
    case noBattery
    case unreadable
    case missingTelemetry

    public var errorDescription: String? {
        switch self {
        case .noBattery:
            return "This Mac has no battery controller, so whole Mac power is not available."
        case .unreadable:
            return "Could not read the battery controller."
        case .missingTelemetry:
            return "The battery controller has no power telemetry on this Mac."
        }
    }
}

/// Readings that change every second, taken from the SMC.
/// The battery controller (`AppleSmartBattery`) refreshes only once a minute,
/// so these are used first and the controller values are the fallback.
public struct LiveReadings: Equatable, Sendable {
    /// PSTR: power of the whole system, in watts.
    public var systemWatts: Double?
    /// PDTR: DC power coming from the adapter into the Mac, in watts.
    public var adapterWatts: Double?
    /// B0AV, in millivolts.
    public var batteryMillivolts: Double?
    /// B0AC, in milliamps. Negative while the battery gives power.
    public var batteryMilliamps: Double?
    /// The moment the numbers describe. nil means "now".
    public var date: Date?

    public init(
        systemWatts: Double? = nil,
        adapterWatts: Double? = nil,
        batteryMillivolts: Double? = nil,
        batteryMilliamps: Double? = nil,
        date: Date? = nil
    ) {
        self.systemWatts = systemWatts
        self.adapterWatts = adapterWatts
        self.batteryMillivolts = batteryMillivolts
        self.batteryMilliamps = batteryMilliamps
        self.date = date
    }

    /// Battery pack power in mW, if voltage and current are both known.
    var batteryMilliwatts: Double? {
        guard let batteryMillivolts, let batteryMilliamps else { return nil }
        return batteryMillivolts * batteryMilliamps / 1000
    }
}

/// Reads the `AppleSmartBattery` registry entry (a dictionary).
public enum SystemPowerParser {
    public static func parse(
        _ properties: [String: Any],
        live: LiveReadings? = nil,
        date: Date = Date()
    ) throws -> SystemPowerSnapshot {
        let telemetry = properties["PowerTelemetryData"] as? [String: Any] ?? [:]
        let battery = properties["BatteryData"] as? [String: Any] ?? [:]
        let adapter = properties["AdapterDetails"] as? [String: Any] ?? [:]

        guard let load = live?.systemWatts.map({ $0 * 1000 }) ?? number(telemetry["SystemLoad"]) else {
            throw SystemPowerError.missingTelemetry
        }
        let storedInput = number(telemetry["SystemPowerIn"]) ?? 0
        let liveInput = live?.adapterWatts.map { $0 * 1000 }
        let powerState = state(of: properties)

        return SystemPowerSnapshot(
            state: powerState,
            systemLoadMilliwatts: max(0, load),
            batteryMilliwatts: live?.batteryMilliwatts
                ?? storedBatteryPower(battery: battery, telemetry: telemetry, properties: properties),
            adapterInputMilliwatts: max(0, liveInput ?? storedInput),
            adapterLossMilliwatts: adapterLoss(telemetry: telemetry, storedInput: storedInput, liveInput: liveInput),
            batteryPercent: Int(number(properties["CurrentCapacity"]) ?? 0),
            adapterRatedWatts: number(adapter["Watts"]).map { Int($0) },
            minutesRemaining: powerState == .battery ? minutes(properties["TimeRemaining"]) : nil,
            minutesToFull: powerState == .charging ? minutes(properties["AvgTimeToFull"]) : nil,
            date: live?.date ?? date
        )
    }

    /// AdapterEfficiencyLoss is not in mW. Like WallEnergyEstimate it is in
    /// "mW divided by 3.6" (micro watt-hours per one second tick), so 3.6 turns
    /// it into mW. This comes from the numbers in many Mac dumps, not from a
    /// meter at the socket.
    static let telemetryUnit = 3.6

    /// The loss is stored once a minute, with the adapter input of that minute.
    /// When the live adapter input is known, the same share of loss is kept for it.
    private static func adapterLoss(
        telemetry: [String: Any],
        storedInput: Double,
        liveInput: Double?
    ) -> Double {
        let storedLoss = max(0, number(telemetry["AdapterEfficiencyLoss"]) ?? 0) * telemetryUnit
        guard let liveInput, storedInput > 0 else { return storedLoss }
        return storedLoss * liveInput / storedInput
    }

    private static func state(of properties: [String: Any]) -> PowerSourceState {
        let connected = properties["ExternalConnected"] as? Bool ?? false
        let charging = properties["IsCharging"] as? Bool ?? false
        guard connected else { return .battery }
        return charging ? .charging : .pluggedIn
    }

    /// Battery pack power in mW from the values the controller stored (up to a
    /// minute old). Prefers the pack value, then telemetry, then voltage times current.
    private static func storedBatteryPower(
        battery: [String: Any],
        telemetry: [String: Any],
        properties: [String: Any]
    ) -> Double {
        if let power = number(battery["BatteryPower"]) { return power }
        if let power = number(telemetry["BatteryPower"]) { return power }
        let millivolts = number(properties["Voltage"]) ?? 0
        let milliamps = number(properties["Amperage"]) ?? 0
        return millivolts * milliamps / 1000
    }

    /// 65535 means "calculating" and is not a real number of minutes.
    private static func minutes(_ value: Any?) -> Int? {
        guard let minutes = number(value) else { return nil }
        guard minutes > 0, minutes < 65535 else { return nil }
        return Int(minutes)
    }

    /// The registry stores negative numbers as unsigned 64 bit (-1997 is
    /// 18446744073709549619). Reading the bits as signed gives the real value.
    static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return Double(Int64(bitPattern: number.uint64Value))
    }
}
