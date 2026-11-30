// Opens the Settings window on a page. The main window calls `SettingsWindow.open(.server)` (for the
// "Change..." and "Rename..." buttons). A window that is already open learns the page from a notice;
// a window that is made now reads the saved page (see `SettingsPage.atLaunch`).
// Used by SuiteSettingsPage and SettingsView.
import AppKit
import Foundation

enum SettingsWindow {
    /// Posted when a page is asked for. The user info holds the page name under "page".
    static let pageRequested = Notification.Name("uk.co.ecowattsense.settingsPageRequested")

    /// Shows the Settings window (the same one as menu EcoWattSense > Settings) on `page`.
    @MainActor
    static func open(_ page: SettingsPage) {
        request(page, defaults: .standard, center: .default)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        SettingsButton.openSettings()
    }

    /// Saves the page for a window that opens now, and tells a window that is open already.
    @MainActor
    static func request(_ page: SettingsPage, defaults: UserDefaults, center: NotificationCenter) {
        defaults.set(page.rawValue, forKey: SettingsPage.defaultsKey)
        center.post(name: pageRequested, object: nil, userInfo: ["page": page.rawValue])
    }

    /// The page a notice asks for, or nil when the notice names none or an unknown one.
    static func page(from note: Notification) -> SettingsPage? {
        guard let name = note.userInfo?["page"] as? String else { return nil }
        return SettingsPage(rawValue: name)
    }
}
