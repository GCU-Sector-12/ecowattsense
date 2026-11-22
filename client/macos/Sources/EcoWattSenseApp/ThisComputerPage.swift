// ThisComputerPage.swift: the page "This computer" of the main window: the title row, six cards in two columns,
// the 24 hour chart, and the extras of this Mac (where the power goes, power over time, energy since start).
// Values come from the plain types of CardTexts.swift and from HistoryViewModel; the views only show them.
// The page scrolls when it is taller than the window. A Mac without a battery controller shows StartView.
import EcoWattSenseCore
import SwiftUI

struct ThisComputerPage: View {
    @ObservedObject var model: LivePowerModel
    @ObservedObject private var history = AppState.historyView
    @ObservedObject private var reporting = AppState.reporting
    @StateObject private var sendNow = SendNowModel(send: { await AppState.reporting.sendNow() })
    @State private var deviceID = CardText.unknown
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TitleRow()
                cards
                SectionHeading(text: "Last 24 hours")
                chartCard
                detail
            }
            .padding(EdgeInsets(top: 28, leading: 30, bottom: 24, trailing: 16))
        }
        .task(id: "\(reporting.enabled)-\(reporting.state.isRegistered)") { deviceID = Self.readDeviceID() }
    }

    // MARK: - The six cards

    private var cards: some View {
        VStack(spacing: Palette.spacing) {
            HStack(alignment: .top, spacing: Palette.spacing) {
                MonitoringCard(text: monitoring, history: history.snapshot)
                LevelCard(text: level)
            }
            HStack(alignment: .top, spacing: Palette.spacing) {
                PowerCard(text: power)
                LastReportCard(text: lastReport, waiting: reporting.state.waitingReports, serverSet: reporting.canSend, sendNow: sendNow)
            }
            HStack(alignment: .top, spacing: Palette.spacing) {
                DeviceIDCard(value: deviceID)
                WallCard(model: model)
            }
        }
    }

    private var monitoring: MonitoringText {
        MonitoringText.make(isDemo: model.isDemo, hasWholeMac: model.hasWholeMac, rows: history.snapshot.rows, timeZone: .current)
    }

    private var level: LevelText {
        LevelText.make(hasWholeMac: model.hasWholeMac, hasOtherReading: model.latest != nil || model.systemError != nil)
    }

    private var power: PowerText {
        PowerText.make(rows: history.snapshot.rows, now: Date(), timeZone: .current, live: liveReading)
    }

    private var liveReading: LiveReading {
        LiveReading(
            wholeMacWatts: model.system.map { $0.systemLoadMilliwatts / 1000 },
            chipWatts: model.latest.map { $0.totalMilliwatts / 1000 },
            onBattery: model.system.map { $0.state == .battery })
    }

    private var lastReport: LastReportText {
        LastReportText.make(
            sendingOn: reporting.enabled, lastSuccess: reporting.state.lastSuccess, status: reporting.state.status,
            waiting: reporting.state.waitingReports, timeZone: .current)
    }

    // MARK: - Chart and extras

    private var chartCard: some View {
        HistoryChartView(layout: history.snapshot.chart)
            .equatable()
            .frame(height: 220)
            .background(Palette.card)
            .clipShape(RoundedRectangle(cornerRadius: Palette.radius))
            .overlay(RoundedRectangle(cornerRadius: Palette.radius).stroke(Palette.cardEdge))
    }

    /// The extras of this Mac. A Mac without a battery controller shows the start screen here instead.
    @ViewBuilder private var detail: some View {
        if model.system != nil || model.latest != nil {
            LiveDetail(model: model)
        } else {
            StartView(model: model)
        }
    }

    /// The id sits in `device.json` of the files folder. The file is read, never made, so a copy with an empty
    /// folder shows "Unknown" until sending has registered it.
    private static func readDeviceID() -> String {
        let data = try? Data(contentsOf: ReportingModel.launchFiles().device)
        return CardText.shortID(fileText: CardText.deviceID(fromJSON: data))
    }
}

/// The page title, the subtitle, and on the right the name of this Mac, the server status and the hide button.
private struct TitleRow: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("This computer")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("Your computer's activity and monitoring status.")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 12)
            DeviceNameTag()
            ServerStatusIcon().foregroundStyle(Palette.muted)
            HidePageButton()
        }
        .padding(.bottom, 24)
    }
}

/// A section heading (19 semibold).
struct SectionHeading: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(Palette.text)
            .padding(.top, 10)
            .padding(.bottom, 12)
    }
}

/// The name the user gave this Mac, as a small tag. Nothing when there is no name.
private struct DeviceNameTag: View {
    @ObservedObject private var settings = AppState.settings

    var body: some View {
        if let name = DeviceName.clean(settings.deviceName) {
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(Palette.cardGreen))
                .help("The name of this Mac. Change it in Settings > Server.")
        }
    }
}

/// "Hide to the menu bar", the same as the button of the old header. Only while the menu bar item is on.
private struct HidePageButton: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        if settings.showInMenuBar {
            Button { MainWindowRegistry.shared.hide() } label: {
                Label("Hide to the menu bar", systemImage: "menubar.arrow.up.rectangle")
            }
            .focusable(false)
        }
    }
}

/// "This Mac in detail": where the power goes, the live chart and the energy since start.
private struct LiveDetail: View {
    @ObservedObject var model: LivePowerModel
    @ObservedObject private var reporting = AppState.reporting
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading(text: "This Mac in detail")
            VStack(spacing: Palette.spacing) {
                ComponentsCard(model: model)
                ChartCard(
                    points: model.history(lastMinutes: settings.chartMinutes),
                    minutes: settings.chartMinutes,
                    selected: settings.chartSeries)
                HStack(alignment: .top, spacing: Palette.spacing) {
                    energyCard
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var energyCard: some View {
        StatCard(
            title: "Energy since start",
            value: String(format: "%.3f Wh", model.energyWattHours),
            note: "At this power\n\(Format.pence(penceAtThisPower)) per day")
    }

    /// What a whole day would cost if the Mac kept drawing the current power.
    private var penceAtThisPower: Double {
        let milliwatts = model.system?.billableMilliwatts ?? currentMilliwatts
        return EnergyCost.pence(
            watts: milliwatts / 1000,
            hours: 24,
            pencePerKilowattHour: reporting.pencePerKilowattHour(local: settings.pencePerKilowattHour))
    }

    /// Whole Mac when we have it, else the chips only.
    private var currentMilliwatts: Double {
        model.system?.systemLoadMilliwatts ?? model.latest?.totalMilliwatts ?? 0
    }
}
