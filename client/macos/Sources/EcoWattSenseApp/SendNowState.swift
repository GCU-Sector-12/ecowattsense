// SendNowState.swift: the text and the button of "Send now" on the Last report card (same rules as the
// Windows SendNowState.cs), and the small model that remembers "Sending..." and the 30 second lock.
// Who uses it: the Last report card (ThisComputerCards.swift). The send itself is `ReportingModel.sendNow()`.
import EcoWattSenseCore
import Foundation

/// Chooses the text and the button state. Pure: the facts come in, the text and the state go out.
enum SendNowState {
    /// How long the button stays off after a click. The engine allows one try in 30 seconds.
    static let lockSeconds = 30.0
    /// The line shown while the send runs.
    static let sendingLine = "Sending..."

    /// The line about the waiting reports: empty when not known, "All reports sent." for 0.
    static func queueLine(_ waiting: Int?) -> String {
        guard let waiting else { return "" }
        guard waiting > 0 else { return "All reports sent." }
        return "Waiting to send: \(waiting) reports"
    }

    /// The line under the report time: "Sending..." while a send runs, else the queue line.
    static func note(waiting: Int?, sending: Bool) -> String {
        sending ? sendingLine : queueLine(waiting)
    }

    /// True when reports wait, a server address and key are set, and the lock after the last click is over.
    static func buttonEnabled(waiting: Int?, serverSet: Bool, now: Date, lockedUntil: Date?) -> Bool {
        guard let waiting, waiting > 0, serverSet else { return false }
        guard let lockedUntil else { return true }
        return now >= lockedUntil
    }
}

/// Remembers that a send runs and when the lock ends. The view reads `sending` and `lockedUntil`.
@MainActor
final class SendNowModel: ObservableObject {
    @Published private(set) var sending = false
    @Published private(set) var lockedUntil: Date?

    private let send: () async -> SendNowResult
    private let now: () -> Date
    private var unlock: Task<Void, Never>?

    /// - Parameters:
    ///   - send: Calls Send now of the reporting service.
    ///   - now: The clock, so a test can move it.
    init(send: @escaping () async -> SendNowResult, now: @escaping () -> Date = { Date() }) {
        self.send = send
        self.now = now
    }

    deinit {
        unlock?.cancel()
    }

    /// A click. Does nothing when the card says the button is off, while a send runs, or inside the lock.
    func click(allowed: Bool) async {
        guard allowed, !sending, isFree else { return }
        sending = true
        lockedUntil = now().addingTimeInterval(SendNowState.lockSeconds)
        _ = await send()
        sending = false
        scheduleUnlock()
    }

    private var isFree: Bool {
        guard let lockedUntil else { return true }
        return now() >= lockedUntil
    }

    /// One wait until the lock ends, so the button comes back without a timer that runs all the time.
    private func scheduleUnlock() {
        unlock?.cancel()
        unlock = Task { [weak self] in await self?.refreshWhenUnlocked() }
    }

    private func refreshWhenUnlocked() async {
        try? await Task.sleep(for: .seconds(SendNowState.lockSeconds))
        guard !Task.isCancelled else { return }
        objectWillChange.send()
    }
}
