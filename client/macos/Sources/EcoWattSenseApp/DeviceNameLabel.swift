import EcoWattSenseCore
import SwiftUI

/// The name the user gave this Mac, shown where the numbers are, so it is clear whose they are.
/// Nothing is shown when there is no name. It is the name in the settings, also while it waits to be sent.
struct DeviceNameLabel: View {
    enum Style {
        /// A small tag in the dark header of the window.
        case tag
        /// A plain line in the menu bar window.
        case line
    }

    @ObservedObject private var settings = AppState.settings
    let style: Style

    var body: some View {
        if let name = DeviceName.clean(settings.deviceName) {
            label(name)
                .lineLimit(1)
                .truncationMode(.tail)
                .help("The name of this Mac. Change it in Settings > Server.")
        }
    }

    @ViewBuilder private func label(_ name: String) -> some View {
        switch style {
        case .tag:
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.14)))
        case .line:
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
    }
}
