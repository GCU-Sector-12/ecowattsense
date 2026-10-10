import EcoWattSenseCore
import SwiftUI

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

/// A big number with a title and a short note. Used in the top row.
struct StatCard: View {
    let title: String
    let value: String
    let note: String

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(text: title)
                Text(value)
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .foregroundStyle(Palette.text)
    }
}

// MARK: - Where the power goes

struct ComponentsCard: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                titleRow
                content
            }
        }
        .foregroundStyle(Palette.text)
    }

    private var titleRow: some View {
        HStack {
            CardTitle(text: "Where the power goes")
            Spacer()
            stopButton
        }
    }

    @ViewBuilder private var stopButton: some View {
        if model.latest != nil {
            Button("Hide detail", action: model.stop).buttonStyle(.link)
        }
    }

    @ViewBuilder private var content: some View {
        if let breakdown = model.breakdown {
            BreakdownRows(breakdown: breakdown)
        } else {
            DetailPrompt(model: model)
        }
    }
}

struct BreakdownRows: View {
    let breakdown: PowerBreakdown

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("CPU", breakdown.cpuMilliwatts)
            row("GPU", breakdown.gpuMilliwatts)
            row("Neural Engine", breakdown.aneMilliwatts)
            restRow
        }
    }

    @ViewBuilder private var restRow: some View {
        if let rest = breakdown.restMilliwatts {
            row("Rest of the Mac", rest)
            Text("Display, memory, storage, wireless, fans and more. Whole Mac minus the three above.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
        }
    }

    private func row(_ name: String, _ milliwatts: Double) -> some View {
        ComponentRow(name: name, milliwatts: milliwatts, share: breakdown.share(of: milliwatts))
    }
}

/// Shown until the user asks for CPU, GPU and Neural Engine detail.
struct DetailPrompt: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("CPU, GPU and Neural Engine are only a part of the total. Reading them needs your administrator password.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
            control
            failure
        }
    }

    @ViewBuilder private var control: some View {
        if model.status == .waitingForPassword || model.status == .running {
            ProgressView().controlSize(.small)
        } else {
            Button("Show CPU, GPU and Neural Engine", action: model.start)
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .controlSize(.large)
        }
    }

    @ViewBuilder private var failure: some View {
        if case .failed(let message) = model.status {
            Text(message).font(.system(size: 13)).foregroundStyle(Palette.muted)
        }
    }
}

struct ComponentRow: View {
    let name: String
    let milliwatts: Double
    let share: Double

    var body: some View {
        HStack(spacing: 12) {
            Text(name)
                .font(.system(size: 15))
                .frame(width: 130, alignment: .leading)
            ShareBar(share: share)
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
