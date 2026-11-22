// The Connect client: asks the server for a client key and waits until the admin approves this
// Mac in the dashboard. Used by the Settings window (a later piece).
import Foundation

/// Waits for a pause. The real one sleeps; tests use one that only writes down the seconds.
public typealias ConnectDelay = @Sendable (TimeInterval) async throws -> Void

public struct ConnectClient: Sendable {
    public init(
        baseURL: URL,
        deviceID: UUID,
        session: URLSession = HTTPServerAPI.makeSession(),
        delay: @escaping ConnectDelay = ConnectClient.sleep,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
    }

    public init?(
        address: String,
        deviceID: UUID,
        session: URLSession = HTTPServerAPI.makeSession(),
        delay: @escaping ConnectDelay = ConnectClient.sleep,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        return nil
    }

    /// The real pause.
    public static func sleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    public func connect(name: String?, onCode: @Sendable (ConnectCode) -> Void) async -> ConnectOutcome {
        .failed(.notAnswered)
    }
}
