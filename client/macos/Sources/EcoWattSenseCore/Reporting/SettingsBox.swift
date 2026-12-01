import Foundation

/// Settings that are only for testing. They win over the server and over commands.
/// They come from launch flags and are never saved.
public struct LocalOverrides: Equatable, Sendable {
    public var reportIntervalSeconds: Int?
    public var pingIntervalSeconds: Int?

    public init(reportIntervalSeconds: Int? = nil, pingIntervalSeconds: Int? = nil) {
        self.reportIntervalSeconds = reportIntervalSeconds
        self.pingIntervalSeconds = pingIntervalSeconds
    }
}

/// The settings in force, read from several places (the recorder and the sync engine).
/// Order of strength: launch flags, then a `set_interval` command, then the server.
public final class SettingsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var server: ServerSettings
    private var commandInterval: Int?
    private var chosenName: String?
    private let overrides: LocalOverrides

    public init(server: ServerSettings = .standard, overrides: LocalOverrides = LocalOverrides()) {
        self.server = server
        self.overrides = overrides
    }

    /// What is in force now.
    public var current: ServerSettings {
        lock.lock()
        defer { lock.unlock() }
        var settings = server
        settings.reportIntervalSeconds = overrides.reportIntervalSeconds ?? commandInterval ?? server.reportIntervalSeconds
        settings.pingIntervalSeconds = overrides.pingIntervalSeconds ?? server.pingIntervalSeconds
        return settings
    }

    /// New settings from the server. A command that changed the interval is forgotten when the
    /// server's settings changed, because then the admin has spoken.
    public func update(server newSettings: ServerSettings) {
        lock.lock()
        defer { lock.unlock() }
        if newSettings.settingsVersion != server.settingsVersion { commandInterval = nil }
        server = newSettings
    }

    /// The name the user gave this Mac. It is theirs, not the server's, so a server never changes it here.
    public var deviceName: String? {
        lock.lock()
        defer { lock.unlock() }
        return chosenName
    }

    public func setDeviceName(_ name: String?) {
        lock.lock()
        defer { lock.unlock() }
        chosenName = DeviceName.clean(name)
    }

    public func setIntervalFromCommand(_ seconds: Int) {
        lock.lock()
        defer { lock.unlock() }
        commandInterval = seconds
    }
}
