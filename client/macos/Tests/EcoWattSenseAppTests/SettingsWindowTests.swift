// Tests of the request to open the Settings window on a page (SettingsWindow.request). The real
// window is not opened: only the saved page and the notice are checked, with a private defaults
// store and a private notification center.
import Foundation
import Testing
@testable import EcoWattSenseApp

@MainActor @Test func aRequestSavesThePageForANewWindow() {
    let defaults = freshDefaults()
    SettingsWindow.request(.server, defaults: defaults, center: NotificationCenter())
    #expect(defaults.string(forKey: SettingsPage.defaultsKey) == "server")
}

@MainActor @Test func aRequestTellsAnOpenWindowWhichPage() {
    let center = NotificationCenter()
    let received = RequestedPages()
    let token = center.addObserver(forName: SettingsWindow.pageRequested, object: nil, queue: nil) { note in
        received.add(SettingsWindow.page(from: note))
    }
    defer { center.removeObserver(token) }
    SettingsWindow.request(.server, defaults: freshDefaults(), center: center)
    #expect(received.pages == [.server])
}

@Test func aNoticeWithAnUnknownPageGivesNothing() {
    let unknown = Notification(name: SettingsWindow.pageRequested, userInfo: ["page": "removed-page"])
    let empty = Notification(name: SettingsWindow.pageRequested)
    #expect(SettingsWindow.page(from: unknown) == nil)
    #expect(SettingsWindow.page(from: empty) == nil)
}

private final class RequestedPages: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [SettingsPage] = []

    func add(_ page: SettingsPage?) {
        guard let page else { return }
        lock.lock()
        defer { lock.unlock() }
        stored.append(page)
    }

    var pages: [SettingsPage] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
