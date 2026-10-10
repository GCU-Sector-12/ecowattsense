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

    /// The whole Mac reading needs no password, so it starts with the app.
    /// Flags for looking at the UI: `-demo YES` (synthetic data, CPU/GPU detail
    /// starts by itself too), `-demoPower battery|charging|plugged`, `-showSettings YES`.
    private func applyLaunchFlags() {
        model.startSystem()
        if model.isDemo { model.start() }
        guard UserDefaults.standard.bool(forKey: "showSettings") else { return }
        SettingsButton.openSettings()
    }
}
