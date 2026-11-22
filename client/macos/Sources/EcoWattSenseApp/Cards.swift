import EcoWattSenseCore
import SwiftUI

/// The card of the window: radius 16, padding 22, no border in light mode (a thin line in dark mode).
/// `fill` is the card color; the green and amber cards give their own. A card fills the height of its row.
struct Card<Content: View>: View {
    var fill: Color = Palette.card
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(Palette.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: Palette.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Palette.radius).stroke(Palette.cardEdge)
            )
    }
}

/// The small label on top of a card (14, muted).
struct CardTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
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
                    .font(.system(size: 30, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.note)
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
                CardTitle(text: "Where the power goes")
                content
            }
        }
        .foregroundStyle(Palette.text)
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
            optionalRow("Memory", breakdown.memoryMilliwatts)
            optionalRow("Display engine", breakdown.displayMilliwatts)
            restRow
        }
    }

    @ViewBuilder private var restRow: some View {
        if let rest = breakdown.restMilliwatts {
            row("Rest of the Mac", rest)
            Text("Display panel and backlight, storage, wireless, fans, conversion losses and more. Whole Mac minus the rows above.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder private func optionalRow(_ name: String, _ milliwatts: Double?) -> some View {
        if let milliwatts {
            row(name, milliwatts)
        }
    }

    private func row(_ name: String, _ milliwatts: Double) -> some View {
        ComponentRow(name: name, milliwatts: milliwatts, share: breakdown.share(of: milliwatts))
    }
}

/// Shown while the chip detail starts, and when it could not be read.
struct DetailPrompt: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            explanation
            control
        }
    }

    @ViewBuilder private var explanation: some View {
        switch model.status {
        case .failed(let message):
            Text("\(message) Or use the administrator password for this session.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
        case .waitingForPassword:
            Text("Waiting for the administrator password.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
        case .stopped, .starting, .running:
            Text("Reading CPU, GPU, memory and Neural Engine.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder private var control: some View {
        if model.canUsePowermetrics {
            Button("Use powermetrics (administrator password)", action: model.startChipsWithPassword)
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .controlSize(.large)
        } else if model.status != .stopped {
            ProgressView().controlSize(.small)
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
