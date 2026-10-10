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
    @StateObject private var model = LivePowerModel()

    var body: some Scene {
        WindowGroup("EcoWattSense") {
            ContentView(model: model)
                .frame(minWidth: 760, minHeight: 640)
        }
        .windowResizability(.contentMinSize)
    }
}
