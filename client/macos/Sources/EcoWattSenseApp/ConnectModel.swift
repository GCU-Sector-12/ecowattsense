// The logic of the "Connect" button in the Server page of the Settings window.
// ConnectRow (the view) only shows the state of this model. The Core Connect client does the
// talking to the server; this file starts it, keeps the one running try, hands an approved key to
// the key store and keeps the lines the window shows. No window code, no Keychain call here:
// both come in through the init, so tests use fakes.
import EcoWattSenseCore
import Foundation

/// What the window shows once the server gave the code: the code and the two addresses.
struct ConnectShown: Equatable, Sendable {
    /// The code in the form `ABCD-EFGH`.
    let userCode: String
    /// `<address>/connect?code=<code>`: opened in the default browser.
    let pageURL: URL
    /// `<address>/connect`: shown as the place to type the code when the browser did not open.
    let typeURL: URL
}

/// What the model needs from the Core Connect client. `ConnectClient` is wrapped by `CoreConnect`.
protocol ConnectRunning: Sendable {
    /// Asks for a code, calls `onCode` once, then waits until the admin approves or it fails.
    func connect(name: String?, onCode: @Sendable (ConnectShown) -> Void) async -> ConnectOutcome
}

/// Where an approved key goes. The real one uses the same path as the Save button of the key row.
@MainActor
protocol KeyKeeping {
    /// Keeps the key. Returns false when it could not be saved (the Keychain refused).
    func keep(_ key: String) -> Bool
}

/// Where the name of this Mac is kept. The real one uses the same path as the Save button of the
/// "This Mac" name row.
@MainActor
protocol NameKeeping {
    /// The name that is stored now (cleaned), or nil when none is.
    var storedName: String? { get }
    /// Keeps the name. Returns false when it was not saved.
    func keep(name: String) -> Bool
}

/// The fixed texts of Connect that the Core client does not give.
enum ConnectText {
    static let connected = "Connected."
    static let keyNotSaved = "Approved, but the key could not be saved in the Keychain. Click Connect again."
    static let connectedNameNotSaved = "Connected. The name was not saved."
    static let cannotStart = "Connect could not start on this Mac."

    /// "Code: ABCD-EFGH".
    static func codeLine(_ code: String) -> String {
        "Code: \(code)"
    }

    /// The text under the code. `typeURL` is `<address>/connect`.
    static func helpLine(typeURL: URL) -> String {
        "Approve this Mac in the dashboard. If the browser did not open, open \(typeURL.absoluteString) and type the code."
    }
}

/// One Connect at a time. Starts the Core client, shows the code, saves the key, says how it ended.
@MainActor
final class ConnectModel: ObservableObject {
    /// "Code: ABCD-EFGH" while it waits for the admin.
    @Published private(set) var codeLine: String?
    /// The text with the page address, while it waits.
    @Published private(set) var helpLine: String?
    /// How the last try ended ("Connected." or one failure line). nil while it waits or after a cancel.
    @Published private(set) var resultLine: String?
    /// True from the click until the end. Also the time the Cancel button shows.
    @Published private(set) var isRunning = false

    private let makeClient: @MainActor (String) -> ConnectRunning?
    private let keeper: KeyKeeping
    private let names: NameKeeping
    private let openPage: @MainActor (URL) -> Void
    private let log: @MainActor (String) -> Void
    private var task: Task<Void, Never>?
    /// Counts the tries. A late answer of an old try (after a cancel) is ignored.
    private var run = 0

    /// - Parameters:
    ///   - makeClient: gives the client for the address text, or nil when none can be made.
    ///   - keeper: takes the approved key.
    ///   - names: takes the name that was sent in the request, after the key.
    ///   - openPage: opens the page address in the default browser. A failure is not an error.
    ///   - log: gets fixed words only, never the key, the code or the address.
    init(
        makeClient: @escaping @MainActor (String) -> ConnectRunning?,
        keeper: KeyKeeping,
        names: NameKeeping,
        openPage: @escaping @MainActor (URL) -> Void,
        log: @escaping @MainActor (String) -> Void
    ) {
        self.makeClient = makeClient
        self.keeper = keeper
        self.names = names
        self.openPage = openPage
        self.log = log
    }

    /// True when there is a line to show.
    var hasLines: Bool {
        codeLine != nil || helpLine != nil || resultLine != nil
    }

    /// The Connect button is on when the address is allowed and no Connect runs.
    func canConnect(address: String) -> Bool {
        !isRunning && ServerAddress.parse(address) != nil
    }

    /// The click. Does nothing while a Connect runs or when the address is not allowed.
    /// - Parameters:
    ///   - address: the text of the address field.
    ///   - name: the text of the "This Mac" name field. Cleaned; nothing left is sent as no name.
    func connect(address: String, name: String) {
        guard canConnect(address: address) else { return }
        guard let client = makeClient(address) else {
            resultLine = ConnectText.cannotStart
            return
        }
        begin()
        let id = run
        let cleanName = DeviceName.clean(name)
        task = Task { await wait(client: client, name: cleanName, run: id) }
    }

    /// The Cancel button: stops the wait and clears the lines.
    func cancel() {
        run += 1
        task?.cancel()
        task = nil
        isRunning = false
        clearLines()
    }

    /// The address field changed. A wait for the old address ends and its lines go.
    func addressChanged() {
        guard isRunning else { return }
        cancel()
    }

    /// The Settings window is closing. A wait ends.
    func windowClosed() {
        cancel()
    }

    // MARK: - One try

    private func begin() {
        run += 1
        isRunning = true
        clearLines()
    }

    private func clearLines() {
        codeLine = nil
        helpLine = nil
        resultLine = nil
    }

    private func wait(client: ConnectRunning, name: String?, run id: Int) async {
        let outcome = await client.connect(name: name, onCode: codeHandler(run: id))
        finish(outcome, sentName: name, run: id)
    }

    /// The Core client calls this off the main actor, so it hops back to the main actor.
    private func codeHandler(run id: Int) -> @Sendable (ConnectShown) -> Void {
        { [weak self] shown in
            Task { @MainActor in self?.show(shown, run: id) }
        }
    }

    private func show(_ shown: ConnectShown, run id: Int) {
        guard id == run, isRunning else { return }
        codeLine = ConnectText.codeLine(shown.userCode)
        helpLine = ConnectText.helpLine(typeURL: shown.typeURL)
        openPage(shown.pageURL)
    }

    private func finish(_ outcome: ConnectOutcome, sentName: String?, run id: Int) {
        guard id == run, isRunning else { return }
        task = nil
        isRunning = false
        codeLine = nil
        helpLine = nil
        resultLine = line(for: outcome, sentName: sentName)
    }

    private func line(for outcome: ConnectOutcome, sentName: String?) -> String? {
        switch outcome {
        case .approved(let key): return keep(key, sentName: sentName)
        case .failed, .cancelled: return outcome.line
        }
    }

    /// The key goes to the key store and nowhere else. It is not kept here after this call.
    private func keep(_ key: ConnectKey, sentName: String?) -> String {
        guard keeper.keep(key.value) else {
            log("connect_key_not_saved")
            return ConnectText.keyNotSaved
        }
        log("connect_key_saved")
        return keepName(sentName) ? ConnectText.connected : ConnectText.connectedNameNotSaved
    }

    /// The name that was sent is saved after the key, only when it is valid and not the stored one.
    /// An empty name saves nothing and never clears the stored one. A failure does not undo the key.
    private func keepName(_ sentName: String?) -> Bool {
        guard let sentName, sentName != names.storedName else { return true }
        guard names.keep(name: sentName) else {
            log("connect_name_not_saved")
            return false
        }
        return true
    }
}
