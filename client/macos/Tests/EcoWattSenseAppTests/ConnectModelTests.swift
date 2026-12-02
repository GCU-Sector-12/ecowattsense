// Tests of the Connect button logic (ConnectModel). A fake Connect client and a fake key store
// stand in for the network and the Keychain, so a test needs no network, no Keychain and no sleep.
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let secretKey = "KEY-SECRET-0123456789"
private let userCode = "ABCD-EFGH"
private let goodAddress = "https://ews.example.com"

/// A Connect client that waits until the test lets it end. A cancel ends it with `.cancelled`.
private final class FakeConnect: ConnectRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String?] = []
    private let stream: AsyncStream<ConnectOutcome>
    private let continuation: AsyncStream<ConnectOutcome>.Continuation
    private let shown: ConnectShown?

    init(shown: ConnectShown? = FakeConnect.sample) {
        self.shown = shown
        (stream, continuation) = AsyncStream.makeStream(of: ConnectOutcome.self)
    }

    static let sample = ConnectShown(
        userCode: userCode,
        pageURL: URL(string: "https://ews.example.com/connect?code=ABCD-EFGH")!,
        typeURL: URL(string: "https://ews.example.com/connect")!
    )

    var names: [String?] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func record(_ name: String?) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(name)
    }

    func end(with outcome: ConnectOutcome) {
        continuation.yield(outcome)
    }

    func connect(name: String?, onCode: @Sendable (ConnectShown) -> Void) async -> ConnectOutcome {
        record(name)
        if let shown { onCode(shown) }
        for await outcome in stream { return outcome }
        return .cancelled
    }
}

@MainActor
private final class FakeKeeper: KeyKeeping {
    private let notes: Notes
    private(set) var kept: [String] = []
    var works = true

    init(notes: Notes) { self.notes = notes }

    func keep(_ key: String) -> Bool {
        kept.append(key)
        notes.order.append("key")
        return works
    }
}

/// The name store: what is stored now, what was saved, and if a save works.
@MainActor
private final class FakeNames: NameKeeping {
    private let notes: Notes
    var storedName: String?
    private(set) var saved: [String] = []
    var works = true

    init(notes: Notes, stored: String? = nil) {
        self.notes = notes
        storedName = stored
    }

    func keep(name: String) -> Bool {
        saved.append(name)
        notes.order.append("name")
        return works
    }
}

@MainActor
private final class Notes {
    /// "key" and "name" in the order they were saved.
    var order: [String] = []
    var logged: [String] = []
    var opened: [URL] = []
    var addresses: [String] = []
}

@MainActor
private struct Rig {
    let model: ConnectModel
    let client: FakeConnect
    let keeper: FakeKeeper
    let names: FakeNames
    let notes: Notes
}

@MainActor
private func rig(shown: ConnectShown? = FakeConnect.sample, canMakeClient: Bool = true, storedName: String? = nil) -> Rig {
    let client = FakeConnect(shown: shown)
    let notes = Notes()
    let keeper = FakeKeeper(notes: notes)
    let names = FakeNames(notes: notes, stored: storedName)
    let model = ConnectModel(
        makeClient: { address in
            notes.addresses.append(address)
            return canMakeClient ? client : nil
        },
        keeper: keeper,
        names: names,
        openPage: { notes.opened.append($0) },
        log: { notes.logged.append($0) }
    )
    return Rig(model: model, client: client, keeper: keeper, names: names, notes: notes)
}

/// Lets the tasks of the model run until `condition` holds. No clock: only yields.
@MainActor
private func settle(_ condition: @MainActor () -> Bool) async {
    var rounds = 0
    while !condition() && rounds < 20_000 {
        await Task.yield()
        rounds += 1
    }
}

@MainActor
private func startAndWaitForCode(_ run: Rig, name: String = "Lab 1") async {
    run.model.connect(address: goodAddress, name: name)
    await settle { run.model.codeLine != nil }
}

// MARK: - The button

@MainActor @Test func theButtonNeedsAValidAddress() {
    let run = rig()
    #expect(!run.model.canConnect(address: ""))
    #expect(!run.model.canConnect(address: "   "))
    #expect(!run.model.canConnect(address: "ftp://ews.example.com"))
    #expect(!run.model.canConnect(address: "http://ews.example.com"))
    #expect(run.model.canConnect(address: goodAddress))
    #expect(run.model.canConnect(address: " https://ews.example.com "))
}

@MainActor @Test func theButtonIsOffWhileConnectRuns() async {
    let run = rig()
    await startAndWaitForCode(run)
    #expect(run.model.isRunning)
    #expect(!run.model.canConnect(address: goodAddress))
}

@MainActor @Test func aSecondClickWhileItRunsDoesNothing() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.model.connect(address: goodAddress, name: "Other")
    #expect(run.notes.addresses.count == 1)
    #expect(run.client.names == ["Lab 1"])
}

@MainActor @Test func aBadAddressStartsNothing() {
    let run = rig()
    run.model.connect(address: "ftp://nope", name: "Lab 1")
    #expect(run.notes.addresses.isEmpty)
    #expect(!run.model.isRunning)
}

// MARK: - A click

@MainActor @Test func aClickShowsTheCodeAndTheText() async {
    let run = rig()
    await startAndWaitForCode(run)
    #expect(run.model.codeLine == "Code: ABCD-EFGH")
    #expect(run.model.helpLine == "Approve this Mac in the dashboard. If the browser did not open, open https://ews.example.com/connect and type the code.")
    #expect(run.model.resultLine == nil)
}

@MainActor @Test func aClickAsksToOpenThePageAddress() async {
    let run = rig()
    await startAndWaitForCode(run)
    #expect(run.notes.opened == [FakeConnect.sample.pageURL])
}

@MainActor @Test func theClientGetsTheAddressAndTheCleanName() async {
    let run = rig()
    await startAndWaitForCode(run, name: "  Lab 1 PC 03  ")
    #expect(run.notes.addresses == [goodAddress])
    #expect(run.client.names == ["Lab 1 PC 03"])
}

@MainActor @Test func anEmptyNameIsSentAsNoName() async {
    let run = rig()
    await startAndWaitForCode(run, name: "   ")
    #expect(run.client.names == [nil])
}

@MainActor @Test func aClientThatCannotBeMadeShowsALine() {
    let run = rig(canMakeClient: false)
    run.model.connect(address: goodAddress, name: "Lab 1")
    #expect(!run.model.isRunning)
    #expect(run.model.resultLine == ConnectText.cannotStart)
    #expect(run.model.codeLine == nil)
}

// MARK: - Approved

@MainActor @Test func approvedSavesTheKeyAndSaysConnected() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.keeper.kept == [secretKey])
    #expect(run.model.resultLine == "Connected.")
    #expect(run.model.codeLine == nil)
    #expect(run.model.helpLine == nil)
    #expect(!run.model.isRunning)
}

@MainActor @Test func aKeychainFailureAfterApprovalSaysSoInPlainWordsAndDropsTheKey() async {
    let run = rig()
    run.keeper.works = false
    await startAndWaitForCode(run)
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.model.resultLine == ConnectText.keyNotSaved)
    #expect(run.model.resultLine == "Approved, but the key could not be saved in the Keychain. Click Connect again.")
    #expect(!String(reflecting: run.model).contains(secretKey))
    #expect(!(run.model.resultLine ?? "").contains(secretKey))
}

// MARK: - The name

@MainActor @Test func approvedSavesTheKeyFirstAndThenTheNewName() async {
    let run = rig(storedName: "Old name")
    await startAndWaitForCode(run, name: "  Lab 1 PC 03 ")
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.notes.order == ["key", "name"])
    #expect(run.names.saved == ["Lab 1 PC 03"])
    #expect(run.model.resultLine == "Connected.")
}

@MainActor @Test func aNameWithNothingStoredYetIsSaved() async {
    let run = rig(storedName: nil)
    await startAndWaitForCode(run, name: "Lab 1")
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.names.saved == ["Lab 1"])
}

@MainActor @Test func theSameNameSavesOnlyTheKey() async {
    let run = rig(storedName: "Lab 1")
    await startAndWaitForCode(run, name: " Lab 1 ")
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.notes.order == ["key"])
    #expect(run.model.resultLine == "Connected.")
}

@MainActor @Test func anEmptyNameSavesNoNameAndKeepsTheStoredOne() async {
    let run = rig(storedName: "Lab 1")
    await startAndWaitForCode(run, name: "   ")
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.notes.order == ["key"])
    #expect(run.names.saved.isEmpty)
    #expect(run.names.storedName == "Lab 1")
}

@MainActor @Test func aFailedNameSaveKeepsTheKeyAndSaysSo() async {
    let run = rig(storedName: "Old name")
    run.names.works = false
    await startAndWaitForCode(run, name: "Lab 1")
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.keeper.kept == [secretKey])
    #expect(run.model.resultLine == "Connected. The name was not saved.")
    #expect(run.model.resultLine == ConnectText.connectedNameNotSaved)
    #expect(run.notes.logged == ["connect_key_saved", "connect_name_not_saved"])
}

@MainActor @Test func noNameIsSavedWhenTheKeyCouldNotBeSaved() async {
    let run = rig(storedName: nil)
    run.keeper.works = false
    await startAndWaitForCode(run, name: "Lab 1")
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    #expect(run.names.saved.isEmpty)
    #expect(run.model.resultLine == ConnectText.keyNotSaved)
}

@MainActor @Test func aFailureOrACancelSavesNoName() async {
    let run = rig(storedName: nil)
    await startAndWaitForCode(run, name: "Lab 1")
    run.client.end(with: .failed(.expired))
    await settle { !run.model.isRunning }
    #expect(run.names.saved.isEmpty)
}

// MARK: - Failures

@MainActor @Test(arguments: [
    (ConnectFailure.notAnswered, "The server did not answer."),
    (ConnectFailure.notSupported, "This server does not support Connect. Type the key."),
    (ConnectFailure.tooManyRequests, "Too many requests. Try again in a few minutes."),
    (ConnectFailure.noClientKey, "The server has no client key set."),
    (ConnectFailure.expired, "The code has expired. Click Connect again."),
])
func aFailureShowsItsOneLine(failure: ConnectFailure, line: String) async {
    let run = rig()
    await startAndWaitForCode(run)
    run.client.end(with: .failed(failure))
    await settle { !run.model.isRunning }
    #expect(run.model.resultLine == line)
    #expect(run.model.codeLine == nil)
    #expect(run.keeper.kept.isEmpty)
    #expect(!run.model.isRunning)
}

@MainActor @Test func aFailureBeforeTheCodeShowsTheLineToo() async {
    let run = rig(shown: nil)
    run.model.connect(address: goodAddress, name: "Lab 1")
    run.client.end(with: .failed(.notSupported))
    await settle { !run.model.isRunning }
    #expect(run.model.resultLine == "This server does not support Connect. Type the key.")
    #expect(run.model.codeLine == nil)
}

@MainActor @Test func theButtonWorksAgainAfterAFailure() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.client.end(with: .failed(.expired))
    await settle { !run.model.isRunning }
    #expect(run.model.canConnect(address: goodAddress))
}

// MARK: - Cancel, address change, closing

@MainActor @Test func cancelClearsTheLines() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.model.cancel()
    #expect(run.model.codeLine == nil)
    #expect(run.model.helpLine == nil)
    #expect(run.model.resultLine == nil)
    #expect(!run.model.isRunning)
    #expect(run.model.canConnect(address: goodAddress))
}

@MainActor @Test func theEndOfACancelledRunChangesNothing() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.model.cancel()
    run.client.end(with: .approved(ConnectKey(secretKey)))
    for _ in 0..<200 { await Task.yield() }
    #expect(run.keeper.kept.isEmpty)
    #expect(run.model.resultLine == nil)
}

@MainActor @Test func anAddressChangeWhileWaitingCancelsAndClears() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.model.addressChanged()
    #expect(!run.model.isRunning)
    #expect(run.model.codeLine == nil)
    #expect(run.model.helpLine == nil)
    #expect(run.model.resultLine == nil)
}

@MainActor @Test func anAddressChangeWhenNothingWaitsKeepsTheLine() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.client.end(with: .failed(.notAnswered))
    await settle { !run.model.isRunning }
    run.model.addressChanged()
    #expect(run.model.resultLine == "The server did not answer.")
}

@MainActor @Test func closingTheWindowCancelsTheWait() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.model.windowClosed()
    #expect(!run.model.isRunning)
    #expect(run.model.codeLine == nil)
}

@MainActor @Test func aNewConnectWorksAfterACancel() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.model.cancel()
    run.model.connect(address: goodAddress, name: "Lab 1")
    #expect(run.model.isRunning)
    #expect(run.notes.addresses.count == 2)
}

// MARK: - Logs

@MainActor @Test func theLogNeverHoldsTheKeyTheCodeOrTheAddress() async {
    let run = rig()
    await startAndWaitForCode(run)
    run.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !run.model.isRunning }
    let all = run.notes.logged.joined(separator: "\n")
    #expect(!all.contains(secretKey))
    #expect(!all.contains(userCode))
    #expect(!all.contains("ews.example.com"))
    #expect(!run.notes.logged.isEmpty)
}

@MainActor @Test func theLogHoldsFixedWordsOnly() async {
    let ok = rig()
    await startAndWaitForCode(ok)
    ok.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !ok.model.isRunning }
    #expect(ok.notes.logged == ["connect_key_saved"])

    let bad = rig()
    bad.keeper.works = false
    await startAndWaitForCode(bad)
    bad.client.end(with: .approved(ConnectKey(secretKey)))
    await settle { !bad.model.isRunning }
    #expect(bad.notes.logged == ["connect_key_not_saved"])
}

// MARK: - The texts

@Test func theCodeLineAndTheHelpLineAreFixed() {
    #expect(ConnectText.codeLine("ABCD-EFGH") == "Code: ABCD-EFGH")
    let typeURL = URL(string: "http://127.0.0.1:8000/connect")!
    #expect(ConnectText.helpLine(typeURL: typeURL) == "Approve this Mac in the dashboard. If the browser did not open, open http://127.0.0.1:8000/connect and type the code.")
}
