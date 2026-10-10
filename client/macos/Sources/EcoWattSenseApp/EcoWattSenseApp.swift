import AppKit
import SwiftUI

/// Closing the window quits the app. That also stops powermetrics.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct EcoWattSenseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var settings = AppSettings()
    @StateObject private var model = LivePowerModel.make()

    var body: some Scene {
        WindowGroup("EcoWattSense") {
            ContentView(model: model)
                .environmentObject(settings)
                .frame(minWidth: 760, minHeight: 640)
                .task { applyLaunchFlags() }
        }
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView().environmentObject(settings)
        }
    }

    /// Flags for looking at the UI. Start the app with `-demo YES` (synthetic
    /// data, starts by itself, no password) and `-showSettings YES`.
    private func applyLaunchFlags() {
        if model.isDemo { model.start() }
        guard UserDefaults.standard.bool(forKey: "showSettings") else { return }
        SettingsButton.openSettings()
    }
}
