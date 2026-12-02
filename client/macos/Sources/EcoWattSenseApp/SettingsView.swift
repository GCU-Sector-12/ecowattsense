import AppKit
import SwiftUI

/// The Settings window (menu EcoWattSense > Settings, or Command-comma).
/// Built like System Settings: a sidebar with the pages, and grouped settings on the right.
struct SettingsView: View {
    // Not `@AppStorage`: a launch flag (`-settingsPage server`) stands in front of the saved value
    // for every read, so the page could never be changed. The page is read once, and saved on a click.
    @State private var page = SettingsPage.atLaunch

    private var selection: Binding<SettingsPage?> {
        Binding(
            get: { page },
            set: { choose($0 ?? page) }
        )
    }

    private func choose(_ chosen: SettingsPage) {
        page = chosen
        UserDefaults.standard.set(chosen.rawValue, forKey: SettingsPage.defaultsKey)
    }

    var body: some View {
        HStack(spacing: 0) {
            List(SettingsPage.allCases, selection: selection) { row in
                SidebarRow(page: row)
            }
            .listStyle(.sidebar)
            .frame(width: 200)

            Divider()

            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 700, height: 500)
        .background(WindowTitle(page.title))
        .background(WindowCloseWatcher(onClose: connectWindowClosed))
        // The main window asked for a page (SettingsWindow.open): "Change..." and "Rename...".
        .onReceive(NotificationCenter.default.publisher(for: SettingsWindow.pageRequested)) { handleRequest($0) }
    }

    private func handleRequest(_ note: Notification) {
        guard let requested = SettingsWindow.page(from: note) else { return }
        choose(requested)
    }

    /// Closing the Settings window ends a Connect that waits.
    private func connectWindowClosed() {
        AppState.connect.windowClosed()
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .general: GeneralSettings()
        case .appearance: AppearanceSettings()
        case .chart: ChartSettings()
        case .electricity: ElectricitySettings()
        case .server: ReportingSettings()
        case .about: AboutSettings()
        }
    }
}

/// Puts the name of the page in the title of the window, like System Settings does.
/// (`navigationTitle` only works inside a navigation view, and that one adds a toolbar.)
struct WindowTitle: NSViewRepresentable {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { view.window?.title = title }
    }
}

/// Tells when the window it sits in is closing (the red button or ⌘W). The notice is a selector based
/// observer, which the system removes by itself when the view goes away.
struct WindowCloseWatcher: NSViewRepresentable {
    let onClose: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = CloseWatcherView()
        view.onClose = onClose
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? CloseWatcherView)?.onClose = onClose
    }
}

private final class CloseWatcherView: NSView {
    var onClose: () -> Void = {}

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowIsClosing), name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func windowIsClosing() {
        onClose()
    }
}

/// The small gray text under a group of settings, at the left edge like in System Settings.
struct Footnote: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            // A tall form (the Server page) gave the footer one line only. This lets it grow.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A row of the sidebar: a colored rounded square with a white symbol, and the name.
struct SidebarRow: View {
    let page: SettingsPage

    var body: some View {
        Label {
            Text(page.title)
        } icon: {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(page.color)
                Image(systemName: page.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)
        }
        .tag(page)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Start at login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
            } footer: {
                Footnote(settings.launchAtLoginMessage ?? "Starts EcoWattSense when you log in to this Mac.")
            }

            Section {
                Toggle("Pause CPU, GPU and memory while the window is hidden", isOn: $settings.pauseWhenHidden)
            } header: {
                Text("Energy use")
            } footer: {
                Footnote("Reading the chip detail takes a few percent of a core, and powermetrics runs next to it. With this on, both stop while nobody looks at the window or the menu bar window, and start again when you open it. The whole Mac power and the menu bar title keep running, at a tiny cost.")
            }

            Section {
                Toggle("Show power in the menu bar", isOn: $settings.showInMenuBar)
                Toggle("Hide the Dock icon when the window is closed", isOn: $settings.hideDockIcon)
                    .disabled(!settings.showInMenuBar)
            } header: {
                Text("Menu bar")
            } footer: {
                Footnote("With the menu bar item on, closing the window keeps measuring. Quit from the menu bar item, the Dock icon, or with ⌘Q. Hide the Dock icon only if you can see the menu bar item: a full menu bar can hide it, and then there is no way back to the window.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Appearance

struct AppearanceSettings: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppearanceChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
            } footer: {
                Footnote("Match macOS turns dark mode on when your Mac uses dark mode.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Chart

struct ChartSettings: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section("Time range") {
                Picker("Show the last", selection: $settings.chartMinutes) {
                    ForEach(AppSettings.chartMinutesOptions, id: \.self) { minutes in
                        Text(minutes == 1 ? "1 minute" : "\(minutes) minutes").tag(minutes)
                    }
                }
            }

            Section {
                ForEach(ChartSeries.allCases) { series in
                    Toggle(isOn: isShown(series)) {
                        SeriesLabel(series: series)
                    }
                }
            } header: {
                Text("Lines")
            } footer: {
                Footnote("Lines that are an estimate or a difference (From the wall, Rest of the Mac) are dashed. Battery is signed: above 0 it charges, below 0 it gives power.")
            }
        }
        .formStyle(.grouped)
    }

    private func isShown(_ series: ChartSeries) -> Binding<Bool> {
        Binding(
            get: { settings.chartSeries.contains(series) },
            set: { settings.setSeries(series, visible: $0) }
        )
    }
}

// MARK: - Electricity

struct ElectricitySettings: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var reporting = AppState.reporting

    var body: some View {
        Form {
            Section {
                LabeledContent("Price") {
                    HStack(spacing: 6) {
                        TextField("Price", value: $settings.pencePerKilowattHour, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                        Text("p per kWh").foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Footnote("Used for the cost per day when there is no price from the server. 25 p is a placeholder until the team chooses the first tariff.")
            }
            serverPrice
        }
        .formStyle(.grouped)
    }

    /// The server's price wins while sending is set up, and the Mac remembers the last one it was given.
    @ViewBuilder private var serverPrice: some View {
        if reporting.usesServerPrice {
            Section {
                LabeledContent("Price from the server", value: "\(Format.number(reporting.state.settings.pencePerKilowattHour)) p per kWh")
            } footer: {
                Footnote("This price is used for the cost per day while sending reports is on. The price above is used when it is off.")
            }
        }
    }
}

// MARK: - About

struct AboutSettings: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development build"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 72, height: 72)
                    Text("EcoWattSense").font(.title2.weight(.semibold))
                    Text("Version \(version)").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            Section {
                LabeledContent("Whole Mac", value: "Battery controller and SMC")
                LabeledContent("CPU, GPU, memory, display engine", value: "Chip energy counters")
                LabeledContent("From the wall", value: "Estimate")
                LabeledContent("Rest of the Mac", value: "Whole Mac minus the chip parts")
            } header: {
                Text("Where the numbers come from")
            } footer: {
                Footnote("The chip numbers need a one-time setup, see Scripts/install-passwordless-powermetrics.sh. Whole Mac needs no password.")
            }
        }
        .formStyle(.grouped)
    }
}

/// A color dot with the name of a chart line, and a short note under it.
struct SeriesLabel: View {
    let series: ChartSeries

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(series.color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(series.title)
                hint
            }
        }
    }

    @ViewBuilder private var hint: some View {
        if let text = series.hint {
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Closes the window and leaves the app in the menu bar. Only shown when the menu bar item is on.
struct HideToMenuBarButton: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        if settings.showInMenuBar {
            Button(action: hide) {
                Image(systemName: "menubar.arrow.up.rectangle")
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Hide to the menu bar")
        }
    }

    private func hide() {
        MainWindowRegistry.shared.hide()
    }
}

/// Gear button for the header. It opens the same Settings window.
struct SettingsButton: View {
    var body: some View {
        Button(action: SettingsButton.openSettings) {
            Image(systemName: "gearshape")
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Settings (⌘,)")
    }

    static func openSettings() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
}
