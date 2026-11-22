import EcoWattSenseCore
import SwiftUI

/// The main window: the sidebar on the left and the page that the sidebar selects.
struct ContentView: View {
    @ObservedObject var model: LivePowerModel
    @State private var page = WindowPage.computer

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(selection: $page)
            pageView
        }
        .background(Palette.page)
        .background(WindowReader())
    }

    @ViewBuilder private var pageView: some View {
        switch page {
        case .computer: ThisComputerPage(model: model)
        case .settings: SuiteSettingsPage()
        }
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
        .padding(.top, 24)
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
