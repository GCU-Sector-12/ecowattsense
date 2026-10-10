import AppKit
import SwiftUI

/// The Settings window (menu EcoWattSense > Settings, or Command-comma).
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            startupSection
            appearanceSection
            chartSection
            seriesSection
            electricitySection
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var startupSection: some View {
        Section("Startup") {
            Toggle("Start at login", isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            loginMessage
            Toggle("Show power in the menu bar", isOn: $settings.showInMenuBar)
            Text("With it on, closing the window keeps measuring. Quit from the menu bar item or the Dock icon, or with ⌘Q.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("Hide the Dock icon when the window is closed", isOn: $settings.hideDockIcon)
                .disabled(!settings.showInMenuBar)
            Text("Only if you can see the menu bar item. A full menu bar can hide it, and then there is no way back to the window.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var loginMessage: some View {
        if let message = settings.launchAtLoginMessage {
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: $settings.appearance) {
                ForEach(AppearanceChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            Text("Match macOS turns dark mode on when your Mac uses dark mode.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var chartSection: some View {
        Section("Chart") {
            Picker("Time range", selection: $settings.chartMinutes) {
                ForEach(AppSettings.chartMinutesOptions, id: \.self) { minutes in
                    Text("\(minutes) min").tag(minutes)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var seriesSection: some View {
        Section("Show on the chart") {
            ForEach(ChartSeries.allCases) { series in
                Toggle(isOn: isShown(series)) {
                    SeriesLabel(series: series)
                }
                .toggleStyle(.checkbox)
            }
        }
    }

    private func isShown(_ series: ChartSeries) -> Binding<Bool> {
        Binding(
            get: { settings.chartSeries.contains(series) },
            set: { settings.setSeries(series, visible: $0) }
        )
    }

    private var electricitySection: some View {
        Section("Electricity") {
            TextField(
                "Price, pence per kWh",
                value: $settings.pencePerKilowattHour,
                format: .number
            )
            Text("Used for the cost per day. 25 p is a placeholder until the team chooses the first tariff.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
