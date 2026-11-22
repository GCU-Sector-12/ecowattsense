// The "Connect" rows of the Server page of the Settings window, under the key row: the Connect
// and Cancel buttons, the code, the text with the page address and the result line.
// It only shows the state of ConnectModel (AppState.connect). Used by ReportingSettings.
import Combine
import SwiftUI

/// The buttons and the lines of Connect. `name` is the text of the "This Mac" name field.
struct ConnectRow: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var connect = AppState.connect
    let name: String

    var body: some View {
        Group {
            buttons
            lines
        }
        // The address field changed while it waits: the old wait ends.
        .onReceive(settings.$serverURL.dropFirst()) { _ in connect.addressChanged() }
    }

    private var buttons: some View {
        LabeledContent("Connect") {
            HStack(spacing: 8) {
                Button("Connect", action: start)
                    .disabled(!connect.canConnect(address: settings.serverURL))
                cancelButton
            }
        }
    }

    @ViewBuilder private var lines: some View {
        if connect.hasLines {
            ConnectLines(connect: connect)
        }
    }

    @ViewBuilder private var cancelButton: some View {
        if connect.isRunning {
            Button("Cancel") { connect.cancel() }
        }
    }

    private func start() {
        connect.connect(address: settings.serverURL, name: name)
    }
}

/// The code, the text under it and the result. A line is only there when it has text.
struct ConnectLines: View {
    @ObservedObject var connect: ConnectModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            line(connect.codeLine, bold: true)
            line(connect.helpLine, bold: false)
            line(connect.resultLine, bold: false)
        }
    }

    @ViewBuilder private func line(_ text: String?, bold: Bool) -> some View {
        if let text {
            Text(text)
                .font(bold ? .body.weight(.semibold) : .callout)
                .foregroundStyle(bold ? .primary : .secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}
