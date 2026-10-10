import AppKit
import SwiftUI

/// The Settings window (menu EcoWattSense > Settings, or Command-comma).
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            appearanceSection
            chartSection
            electricitySection
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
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
