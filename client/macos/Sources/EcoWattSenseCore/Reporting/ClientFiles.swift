import Foundation

/// The files the client keeps. They live in one folder, so a test can use a temporary one.
/// The device ID is NOT in the app settings (UserDefaults): resetting the settings must not
/// make the server think this is a new computer.
public struct ClientFiles: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// ~/Library/Application Support/EcoWattSense
    public static func standard() -> ClientFiles {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ClientFiles(directory: base.appendingPathComponent("EcoWattSense", isDirectory: true))
    }

    public var reports: URL { directory.appendingPathComponent("reports.json") }
    public var device: URL { directory.appendingPathComponent("device.json") }
    public var serverSettings: URL { directory.appendingPathComponent("server-settings.json") }
    public var registration: URL { directory.appendingPathComponent("registration.json") }
    /// Held by the one running copy of the app. See `InstanceLock`.
    public var instanceLock: URL { directory.appendingPathComponent("instance.lock") }

    public var registrationStore: FileRegistrationStore { FileRegistrationStore(file: registration) }

    private struct DeviceFile: Codable {
        let deviceID: UUID

        enum CodingKeys: String, CodingKey { case deviceID = "device_id" }
    }

    /// The random ID of this computer, made at the first start. It never changes.
    public func deviceID() throws -> UUID {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: device), let file = try? Wire.decoder().decode(DeviceFile.self, from: data) {
            return file.deviceID
        }
        let created = DeviceFile(deviceID: UUID())
        try Wire.encoder().encode(created).write(to: device, options: .atomic)
        return created.deviceID
    }

    /// The last settings the server gave us. Used when the server cannot be reached.
    public func loadServerSettings() -> ServerSettings? {
        guard let data = try? Data(contentsOf: serverSettings) else { return nil }
        return try? Wire.decoder().decode(ServerSettings.self, from: data)
    }

    public func save(_ settings: ServerSettings) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? Wire.encoder().encode(settings) else { return }
        try? data.write(to: serverSettings, options: .atomic)
    }
}
