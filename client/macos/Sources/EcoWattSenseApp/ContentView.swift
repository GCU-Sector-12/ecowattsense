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
    }

    @ViewBuilder private var content: some View {
        if let latest = model.latest {
            LiveView(model: model, latest: latest)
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
            Spacer()
            Text(statusText).font(.system(size: 13)).opacity(0.75)
            actionButton
            SettingsButton()
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 24)
        .frame(height: 56)
        .background(Palette.header)
    }

    private var statusText: String {
        switch model.status {
        case .stopped: return "Not measuring"
        case .waitingForPassword: return "Waiting for administrator password"
        case .running: return model.isDemo ? "Demo data, not measured" : "Measuring live"
        case .failed: return "Stopped"
        }
    }

    @ViewBuilder private var actionButton: some View {
        if model.canStart {
            Button("Start", action: model.start)
        } else {
            Button("Stop", action: model.stop)
        }
    }
}

// MARK: - Before the first sample

struct StartView: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 48))
                .foregroundStyle(Palette.accent)
            Text("Measure this Mac").font(.system(size: 22, weight: .semibold))
            Text("Reads CPU, GPU and Neural Engine power from the hardware. macOS asks for your administrator password because powermetrics needs it.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            startControl
            failureMessage
            Spacer()
        }
        .foregroundStyle(Palette.text)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var startControl: some View {
        if model.status == .waitingForPassword {
            ProgressView().controlSize(.small).padding(.top, 8)
        } else {
            Button("Start measuring", action: model.start)
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .controlSize(.large)
                .padding(.top, 8)
        }
    }

    @ViewBuilder private var failureMessage: some View {
        if case .failed(let message) = model.status {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
    }
}

// MARK: - Live data

struct LiveView: View {
    @ObservedObject var model: LivePowerModel
    @EnvironmentObject private var settings: AppSettings
    let latest: PowerSample

    var body: some View {
        VStack(spacing: Palette.spacing) {
            HStack(spacing: Palette.spacing) {
                TotalCard(sample: latest, averageWatts: model.averageWatts)
                EnergyCard(
                    wattHours: model.energyWattHours,
                    samples: model.sampleCount,
                    penceAtThisPower: penceAtThisPower
                )
            }
            ComponentsCard(sample: latest)
            ChartCard(
                points: model.history(lastMinutes: settings.chartMinutes),
                minutes: settings.chartMinutes
            )
        }
        .padding(24)
    }

    /// What a whole day would cost if the Mac kept drawing the current power.
    private var penceAtThisPower: Double {
        EnergyCost.pence(
            watts: latest.totalMilliwatts / 1000,
            hours: 24,
            pencePerKilowattHour: settings.pencePerKilowattHour
        )
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card)
            .clipShape(RoundedRectangle(cornerRadius: Palette.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Palette.radius).stroke(Palette.border)
            )
    }
}

struct CardTitle: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.muted)
    }
}

struct TotalCard: View {
    let sample: PowerSample
    let averageWatts: Double

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(text: "Total power")
                Text(Format.watts(sample.totalMilliwatts))
                    .font(.system(size: 36, weight: .semibold))
                    .monospacedDigit()
                Text("Average since start: \(Format.watts(averageWatts * 1000))")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
        }
        .foregroundStyle(Palette.text)
    }
}

struct EnergyCard: View {
    let wattHours: Double
    let samples: Int
    let penceAtThisPower: Double

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(text: "Energy since start")
                Text(String(format: "%.3f Wh", wattHours))
                    .font(.system(size: 36, weight: .semibold))
                    .monospacedDigit()
                Text("\(samples) measurements. At this power: \(Format.pence(penceAtThisPower)) per day")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
        }
        .foregroundStyle(Palette.text)
    }
}

struct ComponentsCard: View {
    let sample: PowerSample

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(text: "Where the power goes")
                ComponentRow(name: "CPU", milliwatts: sample.cpuMilliwatts, total: sample.totalMilliwatts)
                ComponentRow(name: "GPU", milliwatts: sample.gpuMilliwatts, total: sample.totalMilliwatts)
                ComponentRow(name: "Neural Engine", milliwatts: sample.aneMilliwatts, total: sample.totalMilliwatts)
            }
        }
        .foregroundStyle(Palette.text)
    }
}

struct ComponentRow: View {
    let name: String
    let milliwatts: Double
    let total: Double

    var body: some View {
        HStack(spacing: 12) {
            Text(name)
                .font(.system(size: 15))
                .frame(width: 110, alignment: .leading)
            ShareBar(share: total > 0 ? milliwatts / total : 0)
            Text(Format.watts(milliwatts))
                .font(.system(size: 15, weight: .medium))
                .monospacedDigit()
                .frame(width: 80, alignment: .trailing)
        }
    }
}

struct ShareBar: View {
    let share: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: max(geometry.size.width * share, share > 0 ? 6 : 0))
            }
        }
        .frame(height: 10)
    }
}
