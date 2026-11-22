// The bodies of the two Connect calls and the reply type between the network and the checks.
// Used by `ConnectClient`.
import Foundation

/// The body of `POST /api/connect/requests`. A missing name is written as `null`.
struct ConnectStartBody: Encodable {
    let deviceID: UUID
    let deviceName: String?

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case deviceName = "device_name"
        case os
        case deviceType = "device_type"
    }

    /// The OS and the device type are the ones the reports use (`DeviceRegistration`).
    func encode(to encoder: Encoder) throws {
        let reports = DeviceRegistration(deviceName: nil)
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(deviceID.uuidString.lowercased(), forKey: .deviceID)
        try values.encode(deviceName, forKey: .deviceName)
        try values.encode(reports.os, forKey: .os)
        try values.encode(reports.deviceType, forKey: .deviceType)
    }
}

/// The body of `POST /api/connect/claim`. The secret is in the body, never in the address.
struct ConnectClaimBody: Encodable {
    let requestID: String

    enum CodingKeys: String, CodingKey {
        case requestID = "request_id"
    }
}

/// What the network gave back: the status, the type and the bytes (not yet checked).
struct ConnectReply {
    /// Answers are small. A bigger body is not our server.
    static let maxBodyBytes = 16_384

    let status: Int
    let contentType: String?
    let body: Data

    /// The body of a 2xx answer that says it is JSON, or nil. A web page of a public Wi-Fi is nil.
    var json: Data? {
        try? ServerResponse.check(status: status, contentType: contentType, retryAfter: nil, body: body)
    }
}

/// Why a call stopped before there was an answer to check.
enum ConnectStop: Error, Equatable {
    case cancelled
    case failed(ConnectFailure)

    var outcome: ConnectOutcome {
        switch self {
        case .cancelled: .cancelled
        case .failed(let failure): .failed(failure)
        }
    }
}
