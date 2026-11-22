// SendNowStateTests.swift: the text and the button of "Send now" on the Last report card.
// Cases follow Test-SendNow.ps1 of the Windows client. The model test uses a fake send and a fake clock.
import EcoWattSenseCore
import Foundation
import Testing
@testable import EcoWattSenseApp

private let base = Date(timeIntervalSince1970: 1_800_000_000)

@Test func theQueueLineSaysHowManyReportsWait() {
    #expect(SendNowState.queueLine(nil) == "")
    #expect(SendNowState.queueLine(0) == "All reports sent.")
    #expect(SendNowState.queueLine(3) == "Waiting to send: 3 reports")
}

@Test func theNoteShowsSendingInPlaceOfTheQueueLine() {
    #expect(SendNowState.note(waiting: 3, sending: true) == "Sending...")
    #expect(SendNowState.note(waiting: 3, sending: false) == "Waiting to send: 3 reports")
}

@Test func theButtonNeedsWaitingReportsAndAServer() {
    func enabled(_ waiting: Int?, _ server: Bool) -> Bool {
        SendNowState.buttonEnabled(waiting: waiting, serverSet: server, now: base, lockedUntil: nil)
    }
    #expect(enabled(2, true))
    #expect(!enabled(0, true))
    #expect(!enabled(nil, true))
    #expect(!enabled(2, false))
    #expect(!enabled(0, false))
}

@Test func theButtonStaysOffForThirtySecondsAfterAClick() {
    #expect(SendNowState.lockSeconds == 30)
    let until = base.addingTimeInterval(30)
    #expect(!SendNowState.buttonEnabled(waiting: 2, serverSet: true, now: base.addingTimeInterval(29), lockedUntil: until))
    #expect(SendNowState.buttonEnabled(waiting: 2, serverSet: true, now: base.addingTimeInterval(30), lockedUntil: until))
}

/// A send that counts its calls and lets the test see the model while the call runs.
@MainActor
private final class FakeSend {
    var calls = 0
    var sendingDuringCall: [Bool] = []
    weak var model: SendNowModel?

    func run() async -> SendNowResult {
        calls += 1
        sendingDuringCall.append(model?.sending ?? false)
        return .tried(waiting: 0)
    }
}

@MainActor
private final class Clock {
    var now = base
}

@MainActor
private func makeModel(_ send: FakeSend, _ clock: Clock) -> SendNowModel {
    let model = SendNowModel(send: { await send.run() }, now: { clock.now })
    send.model = model
    return model
}

@MainActor @Test func aClickCallsSendNowOnceAndShowsSendingWhileItRuns() async {
    let send = FakeSend()
    let model = makeModel(send, Clock())
    await model.click(allowed: true)
    #expect(send.calls == 1)
    #expect(send.sendingDuringCall == [true])
    #expect(!model.sending)
    #expect(model.lockedUntil == base.addingTimeInterval(30))
}

@MainActor @Test func aClickThatIsNotAllowedDoesNothing() async {
    let send = FakeSend()
    let model = makeModel(send, Clock())
    await model.click(allowed: false)
    #expect(send.calls == 0)
    #expect(model.lockedUntil == nil)
}

@MainActor @Test func aSecondClickWithinThirtySecondsDoesNothing() async {
    let send = FakeSend()
    let clock = Clock()
    let model = makeModel(send, clock)
    await model.click(allowed: true)
    clock.now = base.addingTimeInterval(29)
    await model.click(allowed: true)
    #expect(send.calls == 1)
    clock.now = base.addingTimeInterval(30)
    await model.click(allowed: true)
    #expect(send.calls == 2)
}
