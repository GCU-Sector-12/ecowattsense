import AppKit
import os
import EcoWattSenseCore
import SwiftUI

/// The small window that opens from the menu bar item.
struct MenuBarContent: View {
    @ObservedObject var model: LivePowerModel
    /// Closes the popover after a button was pressed.
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DeviceNameLabel(style: .line)
            readings
            Divider()
            actions
        }
        .padding(16)
        .frame(width: 280)
        .foregroundStyle(Palette.text)
        .background(Palette.page)
    }

    @ViewBuilder private var readings: some View {
        if let system = model.system {
            VStack(alignment: .leading, spacing: 6) {
                Text("WHOLE MAC").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                Text(Format.watts(system.systemLoadMilliwatts))
                    .font(.system(size: 28, weight: .semibold))
                    .monospacedDigit()
                Text(Format.powerSource(system).replacingOccurrences(of: "\n", with: ". "))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                wallLine(system)
                breakdownLines
            }
        } else {
            Text("Reading the power of this Mac.").font(.system(size: 13)).foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder private func wallLine(_ system: SystemPowerSnapshot) -> some View {
        if system.state != .battery {
            line("From the wall (estimate)", Format.watts(system.wallEstimateMilliwatts))
        }
    }

    @ViewBuilder private var breakdownLines: some View {
        if let parts = model.breakdown {
            line("CPU", Format.watts(parts.cpuMilliwatts))
            line("GPU", Format.watts(parts.gpuMilliwatts))
            optionalLine("Memory", parts.memoryMilliwatts)
            optionalLine("Rest of the Mac", parts.restMilliwatts)
        }
    }

    @ViewBuilder private func optionalLine(_ name: String, _ milliwatts: Double?) -> some View {
        if let milliwatts {
            line(name, Format.watts(milliwatts))
        }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).font(.system(size: 12)).foregroundStyle(Palette.muted)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit()
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button("Open EcoWattSense") {
                dismiss()
                MainWindowRegistry.shared.show()
            }
            Button("Settings…") {
                dismiss()
                openSettings()
            }
            Button("Quit EcoWattSense") { NSApp.terminate(nil) }
        }
        .buttonStyle(.link)
    }

    private func openSettings() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        SettingsButton.openSettings()
    }
}

enum MainWindow {
    static let id = "main"
}

/// Hides and shows the main window without ever closing it.
///
/// A window that SwiftUI saw closed cannot be brought back safely. Two things went wrong:
/// - `openWindow` in the content of the menu bar item sent SwiftUI into an endless loop of
///   scene updates when the window closed (stack overflow, the app crashed);
/// - showing a closed window again with AppKit did the same in 2 of 3 runs.
/// So the red button and ⌘W only hide the window (`orderOut`). SwiftUI never learns it was
/// closed, and `makeKeyAndOrderFront` brings the same window back.
@MainActor
final class MainWindowRegistry: NSObject {
    static let shared = MainWindowRegistry()
    private var window: NSWindow?

    /// Called with the window of the main view. The red button is taken over here.
    func remember(_ window: NSWindow?) {
        guard let window, self.window !== window else { return }
        self.window = window
        let button = window.standardWindowButton(.closeButton)
        button?.target = self
        button?.action = #selector(closeButtonClicked)

        // Fully covered by other windows counts as not looking too.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak window] _ in
            guard let window else { return }
            MainActor.assumeIsolated { AppState.model.setWindowVisible(window.occlusionState.contains(.visible)) }
        }
    }

    @objc private func closeButtonClicked() {
        closeOrHide()
    }

    /// What the red button and ⌘W do. With the menu bar item on, the window is only hidden
    /// and the app keeps measuring. Without it, closing the window quits the app.
    func closeOrHide() {
        guard AppSettings.menuBarEnabled() else {
            window?.close()
            return
        }
        hide()
    }

    func hide() {
        Logger(subsystem: "uk.co.ecowattsense", category: "window").info("hide, window known: \(self.window != nil)")
        window?.orderOut(nil)
        AppState.model.setWindowVisible(false)
        // With the Dock icon hidden too, only the menu bar item is left.
        guard AppSettings.hidesDockIcon() else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    /// Shows the window again and brings the Dock icon back if it was hidden.
    func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        AppState.model.setWindowVisible(true)
    }
}

/// Hands the window of the view it is placed in to `MainWindowRegistry`.
struct WindowReader: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowReaderView()
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// A view only has a window once it is on screen, so we wait for that.
private final class WindowReaderView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        MainActor.assumeIsolated { MainWindowRegistry.shared.remember(window) }
    }
}
