import AppKit
import Combine
import EcoWattSenseCore
import SwiftUI

/// The item in the menu bar: the power of the whole Mac, and a small window with more.
///
/// Plain AppKit on purpose, see `AppDelegate`: SwiftUI's `MenuBarExtra` made SwiftUI loop at launch.
@MainActor
final class StatusItemController {
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private let model: LivePowerModel
    private var subscriptions = Set<AnyCancellable>()

    init(settings: AppSettings, model: LivePowerModel) {
        self.model = model
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: MenuBarContent(model: model) { [weak self] in self?.popover.performClose(nil) }
        )

        // Shows or removes the item when the setting changes. The current value comes first.
        settings.$showInMenuBar
            .sink { [weak self] visible in self?.setVisible(visible) }
            .store(in: &subscriptions)

        // The title follows the data, at most once a second.
        model.objectWillChange
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateTitle() } }
            .store(in: &subscriptions)
    }

    private func setVisible(_ visible: Bool) {
        guard visible else {
            remove()
            return
        }
        insert()
    }

    private func insert() {
        guard item == nil else { return }
        let newItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        newItem.button?.image = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: "EcoWattSense")
        newItem.button?.imagePosition = .imageLeading
        newItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        newItem.button?.target = self
        newItem.button?.action = #selector(togglePopover)
        item = newItem
        updateTitle()
    }

    private func remove() {
        popover.performClose(nil)
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
    }

    private func updateTitle() {
        item?.button?.title = " " + Self.title(for: model.system)
    }

    /// "17.4 W", or dashes before the first reading.
    static func title(for system: SystemPowerSnapshot?) -> String {
        guard let system else { return "-- W" }
        return String(format: "%.1f W", system.systemLoadMilliwatts / 1000)
    }

    @objc private func togglePopover() {
        guard let button = item?.button else { return }
        guard !popover.isShown else {
            popover.performClose(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
}
