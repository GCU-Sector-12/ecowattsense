import Foundation

/// How active the Mac is. The numbers are the state codes of the server (KB EWS-A-12).
public enum ActivityState: Int, Codable, Equatable, Sendable {
    case unused = 0
    case idle = 1
    case active = 2
}

/// One report. The field names are the ones of the server contract (`report.schema.json`).
public struct Report: Codable, Equatable, Sendable {
    public let deviceID: UUID
    /// The end of the interval this report covers.
    public let timestamp: Date
    /// The seconds this report covers. Shorter than the setting when the Mac went to sleep.
    public let intervalSeconds: Int
    public let state: ActivityState
    public let idleSeconds: Int
    public let cpuPercent: Double
    public let screenLocked: Bool
    /// True when the Mac ran on its battery at the end of the interval. The server needs this field.
    public let onBattery: Bool
    public let os: String
    public let deviceType: String
    /// Energy taken from the grid (the wall socket) in the interval, in microjoules. This is the number that is
    /// billed. For a laptop it is the work plus the charging plus the adapter loss, and 0 while it runs on its
    /// battery, because the battery is only a buffer.
    public let energyMicrojoules: Int64?
    /// Energy that went into the battery (above 0, charging) or came out of it (below 0), in microjoules.
    public let batteryEnergyMicrojoules: Int64?
    /// Energy the Mac used for its own work, from the grid or from the battery, in microjoules. Not billed.
    public let deviceEnergyMicrojoules: Int64?

    public init(
        deviceID: UUID,
        timestamp: Date,
        intervalSeconds: Int,
        state: ActivityState,
        idleSeconds: Int,
        cpuPercent: Double,
        screenLocked: Bool,
        onBattery: Bool = false,
        os: String = "macos",
        deviceType: String = "laptop",
        energyMicrojoules: Int64?,
        batteryEnergyMicrojoules: Int64? = nil,
        deviceEnergyMicrojoules: Int64? = nil
    ) {
        self.deviceID = deviceID
        self.timestamp = timestamp
        self.intervalSeconds = intervalSeconds
        self.state = state
        self.idleSeconds = idleSeconds
        self.cpuPercent = cpuPercent
        self.screenLocked = screenLocked
        self.onBattery = onBattery
        self.os = os
        self.deviceType = deviceType
        self.energyMicrojoules = energyMicrojoules
        self.batteryEnergyMicrojoules = batteryEnergyMicrojoules
        self.deviceEnergyMicrojoules = deviceEnergyMicrojoules
    }

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case timestamp
        case intervalSeconds = "interval_seconds"
        case state
        case idleSeconds = "idle_seconds"
        case cpuPercent = "cpu_percent"
        case screenLocked = "screen_locked"
        case onBattery = "on_battery"
        case os
        case deviceType = "device_type"
        case energyMicrojoules = "energy_uj"
        case batteryEnergyMicrojoules = "battery_energy_uj"
        case deviceEnergyMicrojoules = "device_energy_uj"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try values.decode(UUID.self, forKey: .deviceID)
        timestamp = try values.decode(Date.self, forKey: .timestamp)
        intervalSeconds = try values.decode(Int.self, forKey: .intervalSeconds)
        state = try values.decode(ActivityState.self, forKey: .state)
        idleSeconds = try values.decode(Int.self, forKey: .idleSeconds)
        cpuPercent = try values.decode(Double.self, forKey: .cpuPercent)
        screenLocked = try values.decode(Bool.self, forKey: .screenLocked)
        // Reports saved before this field existed have none. They count as not on the battery.
        onBattery = try values.decodeIfPresent(Bool.self, forKey: .onBattery) ?? false
        os = try values.decode(String.self, forKey: .os)
        deviceType = try values.decode(String.self, forKey: .deviceType)
        energyMicrojoules = try values.decodeIfPresent(Int64.self, forKey: .energyMicrojoules)
        batteryEnergyMicrojoules = try values.decodeIfPresent(Int64.self, forKey: .batteryEnergyMicrojoules)
        deviceEnergyMicrojoules = try values.decodeIfPresent(Int64.self, forKey: .deviceEnergyMicrojoules)
    }

    /// The server compares the ID as a UUID, but we write it in lower case like the examples do.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(deviceID.uuidString.lowercased(), forKey: .deviceID)
        try values.encode(timestamp, forKey: .timestamp)
        try values.encode(intervalSeconds, forKey: .intervalSeconds)
        try values.encode(state, forKey: .state)
        try values.encode(idleSeconds, forKey: .idleSeconds)
        try values.encode(cpuPercent, forKey: .cpuPercent)
        try values.encode(screenLocked, forKey: .screenLocked)
        try values.encode(onBattery, forKey: .onBattery)
        try values.encode(os, forKey: .os)
        try values.encode(deviceType, forKey: .deviceType)
        try values.encodeIfPresent(energyMicrojoules, forKey: .energyMicrojoules)
        try values.encodeIfPresent(batteryEnergyMicrojoules, forKey: .batteryEnergyMicrojoules)
        try values.encodeIfPresent(deviceEnergyMicrojoules, forKey: .deviceEnergyMicrojoules)
    }
}

/// What the server tells a client when it connects. Keys we do not know are ignored,
/// so the server can add more settings later.
public struct ServerSettings: Codable, Equatable, Sendable {
    public var settingsVersion: Int
    public var reportIntervalSeconds: Int
    public var pingIntervalSeconds: Int
    public var idleThresholdSeconds: Int
    public var unusedThresholdSeconds: Int
    public var noDataAfterCycles: Int
    public var tariffValidFrom: Date
    public var poundsPerKilowattHour: Double
    public var co2KilogramsPerKilowattHour: Double

    /// Used until a server has answered. Version 0 means "never heard from a server".
    public static let standard = ServerSettings(
        settingsVersion: 0,
        reportIntervalSeconds: 300,
        pingIntervalSeconds: 60,
        idleThresholdSeconds: 600,
        unusedThresholdSeconds: 3600,
        noDataAfterCycles: 3,
        tariffValidFrom: Date(timeIntervalSince1970: 946_684_800),
        poundsPerKilowattHour: 0.25,
        co2KilogramsPerKilowattHour: 0.2
    )

    public var isFromServer: Bool {
        settingsVersion > 0
    }

    public var pencePerKilowattHour: Double {
        poundsPerKilowattHour * 100
    }

    enum CodingKeys: String, CodingKey {
        case settingsVersion = "settings_version"
        case reportIntervalSeconds = "report_interval_seconds"
        case pingIntervalSeconds = "ping_interval_seconds"
        case idleThresholdSeconds = "idle_threshold_seconds"
        case unusedThresholdSeconds = "unused_threshold_seconds"
        case noDataAfterCycles = "no_data_after_cycles"
        case tariffValidFrom = "tariff_valid_from"
        case poundsPerKilowattHour = "price_gbp_per_kwh"
        case co2KilogramsPerKilowattHour = "co2_kg_per_kwh"
    }
}

/// The server's answer for one report in a batch.
public struct ReportResult: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case created
        case duplicate
        case rejected
    }

    public let index: Int
    public let status: Status
    public let error: String?
}

struct ReportBatch: Encodable {
    let reports: [Report]

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(reports)
    }
}

struct ReportsAnswer: Decodable {
    let results: [ReportResult]
}

/// Our answer to a command, sent with the next ping.
public struct CommandAck: Codable, Equatable, Sendable {
    public enum Result: String, Codable, Sendable {
        case done
        case failed
        case unsupported
    }

    public let commandID: Int
    public let result: Result

    public init(commandID: Int, result: Result) {
        self.commandID = commandID
        self.result = result
    }

    enum CodingKeys: String, CodingKey {
        case commandID = "command_id"
        case result
    }
}

public struct PingRequest: Codable, Equatable, Sendable {
    public let deviceID: UUID
    public let unsentReports: Int
    public let acks: [CommandAck]

    public init(deviceID: UUID, unsentReports: Int, acks: [CommandAck]) {
        self.deviceID = deviceID
        self.unsentReports = unsentReports
        self.acks = acks
    }

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case unsentReports = "unsent_reports"
        case acks
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(deviceID.uuidString.lowercased(), forKey: .deviceID)
        try values.encode(unsentReports, forKey: .unsentReports)
        try values.encode(acks, forKey: .acks)
    }
}

public struct ServerCommand: Codable, Equatable, Sendable {
    public let id: Int
    public let type: String
    public let params: [String: JSONValue]
    public let expiresAt: Date

    public init(id: Int, type: String, params: [String: JSONValue] = [:], expiresAt: Date) {
        self.id = id
        self.type = type
        self.params = params
        self.expiresAt = expiresAt
    }

    enum CodingKeys: String, CodingKey {
        case id
        case type
        case params
        case expiresAt = "expires_at"
    }
}

public struct PingAnswer: Codable, Equatable, Sendable {
    public let settingsVersion: Int
    public let commands: [ServerCommand]
    /// False: the server has no registration of this computer (it lost its data, or knows the computer only
    /// from its reports). Missing: an older server that does not say, which counts as registered.
    public let registered: Bool?

    public init(settingsVersion: Int, commands: [ServerCommand], registered: Bool? = nil) {
        self.settingsVersion = settingsVersion
        self.commands = commands
        self.registered = registered
    }

    enum CodingKeys: String, CodingKey {
        case settingsVersion = "settings_version"
        case commands
        case registered
    }
}
