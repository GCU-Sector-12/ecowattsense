import AppKit
import SwiftUI

/// The Settings window (menu EcoWattSense > Settings, or Command-comma).
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            appearanceSection
            chartSection
            seriesSection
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
