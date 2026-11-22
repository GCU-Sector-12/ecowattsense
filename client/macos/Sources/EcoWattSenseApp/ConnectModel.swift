// Skeleton for the red run.
import EcoWattSenseCore
import Foundation

struct ConnectShown: Equatable, Sendable {
    let userCode: String
    let pageURL: URL
    let typeURL: URL
}

protocol ConnectRunning: Sendable {
    func connect(name: String?, onCode: @Sendable (ConnectShown) -> Void) async -> ConnectOutcome
}

@MainActor
protocol KeyKeeping {
    func keep(_ key: String) -> Bool
}

enum ConnectText {
    static let cannotStart = ""
    static let keyNotSaved = ""
    static func codeLine(_ code: String) -> String { "" }
    static func helpLine(typeURL: URL) -> String { "" }
}

@MainActor
final class ConnectModel: ObservableObject {
    @Published private(set) var codeLine: String?
    @Published private(set) var helpLine: String?
    @Published private(set) var resultLine: String?
    @Published private(set) var isRunning = false

    init(
        makeClient: @escaping @MainActor (String) -> ConnectRunning?,
        keeper: KeyKeeping,
        openPage: @escaping @MainActor (URL) -> Void,
        log: @escaping @MainActor (String) -> Void
    ) {}

    func canConnect(address: String) -> Bool { false }
    func connect(address: String, name: String) {}
    func cancel() {}
    func addressChanged() {}
    func windowClosed() {}
}
