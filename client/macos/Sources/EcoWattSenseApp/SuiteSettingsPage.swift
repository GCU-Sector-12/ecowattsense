// The page the sidebar item "Settings" of the main window shows. Read only, in the card style of
// the window spec: the settings from the server, this computer and the client version.
// The only changes it offers are "Change..." and "Rename..." (they open the Settings window on its
// Server page) and the box "Start the client at login" (the same setting as "Start at login").
// The texts come from SuiteSettingsText. No Updates card and no Uninstall card (stage 2).
import EcoWattSenseCore
import SwiftUI

/// The Settings page of the main window. `SuiteSettingsPage()` takes the real models, like
/// `SettingsView`; a test or a preview can give its own.
struct SuiteSettingsPage: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var reporting: ReportingModel
    @State private var key = KeyPresence.unknown
    private let keyProbe: () -> KeyPresence

    init(reporting: ReportingModel = AppState.reporting, keyProbe: @escaping () -> KeyPresence = KeyPresence.ofServerKey) {
        self.reporting = reporting
        self.keyProbe = keyProbe
    }

    var body: some View {
        ScrollView {
            SuiteSettingsContent(text: text)
                .padding(EdgeInsets(top: 28, leading: 30, bottom: 24, trailing: 16))
        }
        .background(Palette.suitePage)
        .task(id: settings.serverKeySaved) { key = keyProbe() }
    }

    private var text: SuiteSettingsText {
        SuiteSettingsText(SuiteSettingsFacts.make(
            settings: settings,
            state: reporting.state,
            key: key,
            clientVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            dataFolder: ReportingModel.launchFiles().directory.path
        ))
    }
}

/// The title, the source line and the three cards. Without the scroll view, so it can be drawn alone.
struct SuiteSettingsContent: View {
    let text: SuiteSettingsText

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SuiteSettingsTitle(line: text.sourceLine)
            SuiteServerCard(text: text)
            SuiteComputerCard(text: text)
            SuiteAboutCard(text: text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Settings" (28 bold) and the line that says where the settings come from (14, muted).
struct SuiteSettingsTitle: View {
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Settings")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Palette.suiteText)
            Text(line)
                .font(.system(size: 14))
                .foregroundStyle(Palette.suiteMuted)
        }
        .padding(.bottom, 10)
    }
}

/// Address, key, sending, and the button that opens the Server page of the Settings window.
struct SuiteServerCard: View {
    let text: SuiteSettingsText

    var body: some View {
        SuiteCard(title: "Server") {
            SuiteField(label: "Address", value: text.address)
            SuiteField(label: "Key", value: text.key)
            SuiteField(label: "Sending", value: text.sending)
            Button("Change...", action: openServerPage)
        }
    }

    private func openServerPage() {
        SettingsWindow.open(.server)
    }
}

/// Name, device type, the three values from the server and the start at login box.
struct SuiteComputerCard: View {
    let text: SuiteSettingsText

    var body: some View {
        SuiteCard(title: "This computer") {
            SuiteFieldWithButton(label: "Computer name", value: text.computerName, buttonTitle: "Rename...", action: openServerPage)
            SuiteField(label: "Device type", value: text.deviceType)
            SuiteField(label: "Report interval", value: text.reportInterval)
            SuiteField(label: "Idle after", value: text.idleAfter)
            SuiteField(label: "Unused after", value: text.unusedAfter)
            StartAtLoginBox()
        }
    }

    private func openServerPage() {
        SettingsWindow.open(.server)
    }
}

/// The same setting as "Start at login" in the General page, with its macOS note.
struct StartAtLoginBox: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Start the client at login", isOn: isOn)
                .foregroundStyle(Palette.suiteText)
            SuiteNote(text: settings.launchAtLoginMessage ?? "Starts EcoWattSense when you log in to this Mac.")
        }
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { settings.launchAtLogin },
            set: { settings.setLaunchAtLogin($0) }
        )
    }
}

/// The client version and the folder of the files.
struct SuiteAboutCard: View {
    let text: SuiteSettingsText

    var body: some View {
        SuiteCard(title: "About") {
            SuiteField(label: "Client version", value: text.clientVersion)
            SuiteField(label: "Data folder", value: text.dataFolder)
        }
    }
}
