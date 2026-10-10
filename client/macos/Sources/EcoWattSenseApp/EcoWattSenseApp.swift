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
                .frame(minWidth: 780, minHeight: 760)
                .task { applyLaunchFlags() }
        }
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView().environmentObject(settings)
        }
    }

    /// Neither the whole Mac reading nor the chip detail needs a password, so both start with the app.
    /// Flags for looking at the UI: `-demo YES` (synthetic data),
    /// `-demoPower battery|charging|plugged`, `-showSettings YES`.
    private func applyLaunchFlags() {
        model.startSystem()
        model.startChips()
        guard UserDefaults.standard.bool(forKey: "showSettings") else { return }
        SettingsButton.openSettings()
    }
}
