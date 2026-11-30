import EcoWattSenseCore
import SwiftUI

/// The Server page of the Settings window.
struct ReportingSettings: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var reporting = AppState.reporting
    /// The text of the "This Mac" name field. Connect sends it as the name of this Mac.
    @State private var name = ""

    var body: some View {
        Form {
            sendingSection
            serverSection
            DeviceNameSection(name: $name)
            statusSection
            privacySection
        }
        .formStyle(.grouped)
        .onAppear { name = settings.deviceName }
    }

    private var sendingSection: some View {
        Section {
            Toggle("Send reports to the server", isOn: $settings.sendReports)
        } footer: {
            Footnote("A report is sent every few minutes. The server sets how often. If the server cannot be reached, the reports of the last 7 days wait on this Mac and are sent when it can.")
        }
    }

    private var serverSection: some View {
        Section {
            LabeledContent("Address") {
                TextField("Address", text: $settings.serverURL, prompt: Text("https://…"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
            }
            KeyRow()
            ConnectRow(name: name)
            TestRow()
        } header: {
            Text("Server")
        } footer: {
            Footnote(reporting.problem ?? "The key is kept in the macOS Keychain. Use https://. http:// is only allowed for this Mac and the local network.")
        }
    }

    @ViewBuilder private var statusSection: some View {
        if reporting.enabled {
            Section("Status") {
                LabeledContent("Connection", value: reporting.statusTitle)
                LabeledContent("Last contact", value: lastContact)
                LabeledContent("Waiting to be sent", value: "\(reporting.state.counts.unsent)")
                lostRow
                serverValues
            }
        }
    }

    @ViewBuilder private var lostRow: some View {
        if reporting.state.counts.lostUnsent > 0 {
            LabeledContent("Lost (buffer full)", value: "\(reporting.state.counts.lostUnsent)")
        }
    }

    @ViewBuilder private var serverValues: some View {
        if reporting.state.settings.isFromServer {
            LabeledContent("Report interval", value: "\(reporting.state.settings.reportIntervalSeconds) s")
            LabeledContent("Price", value: "\(Format.number(reporting.state.settings.pencePerKilowattHour)) p per kWh")
            LabeledContent("CO2", value: "\(Format.number(reporting.state.settings.co2KilogramsPerKilowattHour)) kg per kWh")
        }
    }

    private var privacySection: some View {
        Section {
        } footer: {
            Footnote("What is sent: a random ID of this Mac, the time, how many seconds the report covers, active / idle / unused, seconds since the last key or mouse move, CPU load, whether the screen is locked, the energy the Mac used (measured), and the type of computer. Never sent: your name, the name of this Mac, its network address, window titles, files, or anything you type.")
        }
    }

    private var lastContact: String {
        guard let date = reporting.state.lastSuccess else { return "Never" }
        return date.formatted(.relative(presentation: .named))
    }
}

/// The name of this Mac, for the dashboard. It can be set before sending is turned on: it is sent
/// at the first connection, and again each time the user saves it.
private struct DeviceNameSection: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var reporting = AppState.reporting
    @Binding var name: String

    var body: some View {
        Section {
            LabeledContent("Name") {
                HStack(spacing: 8) {
                    TextField("Name", text: $name, prompt: Text("For example Lab 1 PC 03"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 230)
                        .onSubmit(save)
                    Button("Save", action: save)
                }
            }
            LabeledContent("Status", value: reporting.deviceNameStatus)
        } header: {
            Text("This Mac")
        } footer: {
            Footnote("The dashboard shows this name. It is sent when this Mac first connects, and again each time you save. Leave it empty to send no name. It is only what you type here: the app never reads the network name of this Mac.")
        }
    }

    private func save() {
        reporting.saveDeviceName(name)
        name = settings.deviceName
    }
}

/// The key: pasted once, then kept in the Keychain. The field is empty again after it is saved.
private struct KeyRow: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var reporting = AppState.reporting
    @State private var newKey = ""

    var body: some View {
        LabeledContent("Key") {
            HStack(spacing: 8) {
                SecureField("Key", text: $newKey, prompt: Text(settings.serverKeySaved ? "Saved in the Keychain" : "Paste the key"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
                    .onSubmit(save)
                Button("Save", action: save).disabled(newKey.isEmpty)
                Button("Remove") { reporting.removeKey() }.disabled(!settings.serverKeySaved)
            }
        }
    }

    private func save() {
        reporting.saveKey(newKey)
        newKey = ""
    }
}

private struct TestRow: View {
    @ObservedObject private var reporting = AppState.reporting

    var body: some View {
        LabeledContent("Check") {
            HStack(spacing: 8) {
                if let result = reporting.testResult {
                    Text(result).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                Button("Test connection") { Task { await reporting.testConnection() } }
                    .disabled(reporting.isTesting)
            }
        }
    }
}

/// A small cloud in the header, only while sending is on. Neutral colors: green, amber and red
/// are only for the Active / Idle / Unused states.
struct ServerStatusIcon: View {
    @ObservedObject private var reporting = AppState.reporting

    var body: some View {
        if reporting.enabled {
            Image(systemName: reporting.symbol)
                .help("Server: \(reporting.statusTitle). \(reporting.statusDetail)")
        }
    }
}
