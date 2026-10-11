import AppKit
import Combine
import os
import SwiftUI

/// With the menu bar item on, the red button hides the window and the app keeps measuring
/// (see `MainWindowRegistry`). The Dock icon stays, unless the user chose to hide it. With the
/// menu bar item off, closing the window quits the app, which also stops powermetrics.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var subscriptions = Set<AnyCancellable>()

    /// The menu bar item is plain AppKit, not SwiftUI's `MenuBarExtra`. With `MenuBarExtra` in
    /// the scene list SwiftUI sometimes ran into an endless loop of scene updates at launch
    /// (stack overflow, 1 crash in 6 to 20 starts, even when the App did not observe anything).
    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(settings: AppState.settings, model: AppState.model)
        AppState.settings.$pauseWhenHidden
            .sink { AppState.model.pausesWhenHidden = $0 }
            .store(in: &subscriptions)
        // Every whole Mac reading also goes to the reports, window open or not.
        AppState.model.snapshotUpdates
            .sink { AppState.reporting.feed($0) }
            .store(in: &subscriptions)
        AppState.reporting.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !AppSettings.menuBarEnabled()
    }

    /// A click on the Dock icon while the window is hidden. A second copy that is started also comes here:
    /// it asks this copy to show itself and ends (see `SingleInstance`).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Logger(subsystem: "uk.co.ecowattsense", category: "window").info("reopen asked, visible windows: \(flag)")
        guard !flag else { return true }
        MainWindowRegistry.shared.show()
        return false
    }
}

/// The settings and the live data. They are NOT `@StateObject`s of the App on purpose.
/// A `@StateObject` makes the App re-evaluate its whole `body`, and so rebuild the list of
/// scenes, every time the object publishes. The model publishes every second. With a menu bar
/// item in the scene list that sent SwiftUI into an endless loop of scene updates at launch
/// (stack overflow, 1 crash in about 6 starts). The views that show the data observe the
/// objects themselves.
@MainActor
enum AppState {
    static let settings = AppSettings()
    static let model = LivePowerModel.make()
    static let reporting = ReportingModel(settings: settings, isDemo: model.isDemo)
}

struct EcoWattSenseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let settings = AppState.settings
    private let model = AppState.model

    var body: some Scene {
        Window("EcoWattSense", id: MainWindow.id) {
            ContentView(model: model)
                .environmentObject(settings)
                .frame(minWidth: 780, minHeight: 760)
                .task { applyLaunchFlags() }
        }
        .windowResizability(.contentMinSize)
        .commands {
            // ⌘W must hide the window like the red button does, not close it.
            CommandGroup(replacing: .saveItem) {
                Button("Close Window") { MainWindowRegistry.shared.closeOrHide() }
                    .keyboardShortcut("w")
            }
        }

        Settings {
            SettingsView().environmentObject(settings)
        }
    }

    /// Neither the whole Mac reading nor the chip detail needs a password, so both start with the app.
    /// Flags for looking at the UI: `-demo YES` (synthetic data),
    /// `-demoPower battery|charging|plugged`, `-showSettings YES`,
    /// `-closeWindowAfter 4` (closes the window after 4 s, to try hiding to the menu bar).
    private func applyLaunchFlags() {
        model.startSystem()
        model.startChips()
        closeWindowIfAsked()
        guard UserDefaults.standard.bool(forKey: "showSettings") else { return }
        SettingsButton.openSettings()
    }

    private func closeWindowIfAsked() {
        let seconds = UserDefaults.standard.double(forKey: "closeWindowAfter")
        guard seconds > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainWindowRegistry.shared.closeOrHide() }
        // `-reopenAfter 3` brings it back the way the menu bar item does.
        let reopen = UserDefaults.standard.double(forKey: "reopenAfter")
        guard reopen > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + reopen) { MainWindowRegistry.shared.show() }
    }
}
