import EcoWattSenseCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(model: model)
            content
        }
        .background(Palette.page)
        .background(WindowReader())
    }

    @ViewBuilder private var content: some View {
        if model.system != nil || model.latest != nil {
            LiveView(model: model)
        } else {
            StartView(model: model)
        }
    }
}

// MARK: - Header

struct HeaderBar: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.fill").foregroundStyle(Palette.leaf)
            Text("EcoWattSense").font(.system(size: 17, weight: .semibold))
            DeviceNameLabel(style: .tag)
            Spacer()
            Text(statusText).font(.system(size: 13)).opacity(0.75)
            ServerStatusIcon()
            HideToMenuBarButton()
            SettingsButton()
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 24)
        .frame(height: 56)
        .background(Palette.header)
    }

    private var statusText: String {
        guard !model.isDemo else { return "Demo data, not measured" }
        return model.hasWholeMac ? "Measuring live" : "Not measuring"
    }
}

// MARK: - When the battery controller cannot be read

/// Normally the whole Mac reading starts by itself. This screen is only for a
/// Mac without a battery controller, where we can still use powermetrics.
struct StartView: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 48))
                .foregroundStyle(Palette.accent)
            Text("Measure this Mac").font(.system(size: 22, weight: .semibold))
            Text(explanation)
                .font(.system(size: 15))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            startControl
            Spacer()
        }
        .foregroundStyle(Palette.text)
        .frame(maxWidth: .infinity)
    }

    private var explanation: String {
        guard let error = model.systemError else { return "Reading the power of this Mac." }
        return "\(error) CPU, GPU and Neural Engine are read from the chip instead."
    }

    @ViewBuilder private var startControl: some View {
        if model.canUsePowermetrics {
            Button("Use powermetrics (administrator password)", action: model.startChipsWithPassword)
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .controlSize(.large)
                .padding(.top, 8)
        } else {
            ProgressView().controlSize(.small).padding(.top, 8)
        }
    }
}

// MARK: - Live data

struct LiveView: View {
    @ObservedObject var model: LivePowerModel
    @ObservedObject private var reporting = AppState.reporting
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(spacing: Palette.spacing) {
            HStack(alignment: .top, spacing: Palette.spacing) {
                wholeMacCard
                wallCard
                energyCard
            }
            ComponentsCard(model: model)
            ChartCard(
                points: model.history(lastMinutes: settings.chartMinutes),
                minutes: settings.chartMinutes,
                selected: settings.chartSeries
            )
        }
        .padding(24)
    }

    private var wholeMacCard: some View {
        StatCard(
            title: model.hasWholeMac ? "Whole Mac" : "CPU + GPU + ANE",
            value: Format.watts(currentMilliwatts),
            note: "Average since start\n\(Format.watts(model.averageWatts * 1000))"
        )
    }

    @ViewBuilder private var wallCard: some View {
        if let system = model.system {
            StatCard(
                title: "From the wall (estimate)",
                value: Format.watts(system.wallEstimateMilliwatts),
                note: Format.powerSource(system)
            )
        } else {
            StatCard(
                title: "From the wall (estimate)",
                value: "n/a",
                note: "This Mac has no battery controller to read it from"
            )
        }
    }

    private var energyCard: some View {
        StatCard(
            title: "Energy since start",
            value: String(format: "%.3f Wh", model.energyWattHours),
            note: "At this power\n\(Format.pence(penceAtThisPower)) per day"
        )
    }

    /// Whole Mac when we have it, else the chips only.
    private var currentMilliwatts: Double {
        model.system?.systemLoadMilliwatts ?? model.latest?.totalMilliwatts ?? 0
    }

    /// What a whole day would cost if the Mac kept drawing the current power.
    private var penceAtThisPower: Double {
        let milliwatts = model.system?.billableMilliwatts ?? currentMilliwatts
        return EnergyCost.pence(
            watts: milliwatts / 1000,
            hours: 24,
            pencePerKilowattHour: reporting.pencePerKilowattHour(local: settings.pencePerKilowattHour)
        )
    }
}
