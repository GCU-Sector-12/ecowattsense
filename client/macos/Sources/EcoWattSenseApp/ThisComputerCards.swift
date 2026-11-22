// ThisComputerCards.swift: the cards of the page "This computer": Monitoring (with the donut), Level, Power,
// Last report (with "Send now"), Device id and From the wall. Each card shows the text of a plain type of
// CardTexts.swift and decides nothing itself. Used by ThisComputerPage.
import EcoWattSenseCore
import SwiftUI

/// A card with a label on top and the big value under it. The value size is 30 unless the card says 22.
struct ValueBlock: View {
    let title: String
    let value: String
    var size: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: title)
            Text(value)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A small note under a value (12, note color).
struct CardNote: View {
    let text: String
    var color: Color = Palette.note

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Monitoring

struct MonitoringCard: View {
    let text: MonitoringText
    let history: HistorySnapshot

    var body: some View {
        Card(fill: Palette.cardGreen) {
            HStack(alignment: .center, spacing: 12) {
                left
                Spacer(minLength: 0)
                DonutView(layout: history.donut, text: DonutText.make(history.donut))
            }
        }
    }

    private var left: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Monitoring")
            HStack(spacing: 10) {
                Circle().fill(text.isRunning ? Palette.dotRunning : Palette.dotStopped).frame(width: 14, height: 14)
                Text(text.word).font(.system(size: 30, weight: .semibold)).foregroundStyle(Palette.text)
            }
            CardNote(text: text.lastMeasurement)
            DonutLegend(rows: DonutText.make(history.donut).legend)
        }
    }
}

// MARK: - Level and Power

struct LevelCard: View {
    let text: LevelText

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                ValueBlock(title: "Level", value: text.value)
                CardNote(text: text.line)
            }
        }
    }
}

struct PowerCard: View {
    let text: PowerText

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                ValueBlock(title: "Power", value: text.value)
                note
                rows
            }
        }
    }

    @ViewBuilder private var note: some View {
        if !text.note.isEmpty {
            CardNote(text: text.note)
        }
    }

    private var rows: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row("Today", text.today)
            row("Source", text.source)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            CardTitle(text: label).frame(minWidth: 60, alignment: .leading)
            Text(value).font(.system(size: 14)).foregroundStyle(Palette.text)
        }
    }
}

// MARK: - Last report

struct LastReportCard: View {
    let text: LastReportText
    let waiting: Int
    let serverSet: Bool
    @ObservedObject var sendNow: SendNowModel

    var body: some View {
        Card(fill: Palette.cardAmber) {
            VStack(alignment: .leading, spacing: 8) {
                ValueBlock(title: "Last report", value: text.value, size: 22)
                noteLine
                button
            }
        }
    }

    /// The line under the value: how many reports wait, or "Sending..." while a send runs. Nothing when sending is off.
    @ViewBuilder private var noteLine: some View {
        if !text.note.isEmpty {
            CardNote(text: SendNowState.note(waiting: waiting, sending: sendNow.sending), color: Palette.noteOnAmber)
        }
    }

    private var enabled: Bool {
        SendNowState.buttonEnabled(waiting: waiting, serverSet: serverSet, now: Date(), lockedUntil: sendNow.lockedUntil)
    }

    private var button: some View {
        Button("Send now") { Task { await sendNow.click(allowed: enabled) } }
            .disabled(!enabled || sendNow.sending)
            .padding(.top, 4)
    }
}

// MARK: - Device id and From the wall

struct DeviceIDCard: View {
    let value: String

    var body: some View {
        Card { ValueBlock(title: "Device id", value: value, size: 22) }
    }
}

/// "From the wall (estimate)": the card of today, in the new style.
struct WallCard: View {
    @ObservedObject var model: LivePowerModel

    var body: some View {
        if let system = model.system {
            StatCard(
                title: "From the wall (estimate)",
                value: Format.watts(system.wallEstimateMilliwatts),
                note: Format.powerSource(system))
        } else {
            StatCard(
                title: "From the wall (estimate)",
                value: "n/a",
                note: "This Mac has no battery controller to read it from")
        }
    }
}
