import Foundation

/// The name the user gives this Mac, for example "Lab 1 PC 03". It is only what the user types.
/// The app never reads the network name of the Mac, so nothing is sent that the user did not choose.
public enum DeviceName {
    public static let maxLength = 60

    /// Trims it, drops line breaks and other control characters, cuts it to 60 letters.
    /// Nothing left means "no name" (nil).
    public static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let printable = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let trimmed = String(String.UnicodeScalarView(printable)).trimmingCharacters(in: .whitespacesAndNewlines)
        let cut = String(trimmed.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? nil : cut
    }
}

/// The body of `PUT /api/devices/{id}`: the computer registers, or changes its name.
public struct DeviceRegistration: Encodable, Equatable, Sendable {
    public let deviceName: String?
    public let os: String
    public let deviceType: String

    public init(deviceName: String?, os: String = "macos", deviceType: String = "laptop") {
        self.deviceName = deviceName
        self.os = os
        self.deviceType = deviceType
    }

    enum CodingKeys: String, CodingKey {
        case deviceName = "device_name"
        case os
        case deviceType = "device_type"
    }

    /// No name is written as `null`, so the server clears the old one.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(deviceName, forKey: .deviceName)
        try values.encode(os, forKey: .os)
        try values.encode(deviceType, forKey: .deviceType)
    }
}

public struct DeviceAnswer: Decodable, Equatable, Sendable {
    public let deviceID: UUID
    public let deviceName: String?
    /// True when this call made the server know the computer.
    public let created: Bool

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case deviceName = "device_name"
        case created
    }
}

/// What the server has confirmed: this computer is known, with this name (or none).
public struct AcknowledgedRegistration: Codable, Equatable, Sendable {
    public let name: String?

    public init(name: String?) {
        self.name = name
    }
}

/// Keeps the confirmed registration over restarts, so the name is not sent again at each start.
public protocol RegistrationStore: Sendable {
    func load() -> AcknowledgedRegistration?
    func save(_ registration: AcknowledgedRegistration?)
}

/// A file. No file means "never confirmed".
public struct FileRegistrationStore: RegistrationStore {
    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func load() -> AcknowledgedRegistration? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? Wire.decoder().decode(AcknowledgedRegistration.self, from: data)
    }

    public func save(_ registration: AcknowledgedRegistration?) {
        guard let registration else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? Wire.encoder().encode(registration) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
