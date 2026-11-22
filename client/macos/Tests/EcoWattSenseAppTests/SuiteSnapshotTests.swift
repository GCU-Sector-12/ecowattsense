// Draws SuiteSettingsPage into PNG files, in light and dark mode, to look at the result.
// It does nothing unless the environment variable EWS_SNAPSHOT_DIR names a folder, so a normal test
// run writes nothing. Run: EWS_SNAPSHOT_DIR=/some/folder swift test --filter writeTheSuiteSettingsSnapshots
// The page gets its own models (fresh settings in a temporary store, no Keychain, no real files).
import AppKit
import EcoWattSenseCore
import Foundation
import SwiftUI
import Testing
@testable import EcoWattSenseApp

private let width: CGFloat = 760
private let height: CGFloat = 1000

/// A key store that is only in memory.
private final class SnapshotSecrets: SecretStore, @unchecked Sendable {
    func read() -> String? { nil }
    func save(_ secret: String) throws {}
    func remove() {}
}

@MainActor
private func models() -> (AppSettings, ReportingModel) {
    let settings = AppSettings(defaults: freshDefaults(), loginItem: FakeLoginItem())
    let reporting = ReportingModel(settings: settings, secrets: SnapshotSecrets(), environment: [:], overrides: LocalOverrides())
    return (settings, reporting)
}

private func serverFacts() -> SuiteSettingsFacts {
    var facts = SuiteSettingsFacts()
    var server = ServerSettings.standard
    server.settingsVersion = 7
    facts.serverSettings = server
    facts.lastCheck = Date(timeIntervalSince1970: 1_794_665_100)
    facts.address = "https://ews.example.com"
    facts.key = .set
    facts.sendingOn = true
    facts.deviceName = "Lab 1 PC 03"
    facts.clientVersion = "0.1.0"
    facts.dataFolder = "/Users/example/Library/Application Support/EcoWattSense"
    return facts
}

/// Draws the view in a window that is never shown, with the look of light or dark mode.
@MainActor
private func write(_ view: some View, dark: Bool, to url: URL) throws {
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    let png = try #require(rep.representation(using: .png, properties: [:]))
    try png.write(to: url)
}

@MainActor @Test func writeTheSuiteSettingsSnapshots() throws {
    guard let folder = ProcessInfo.processInfo.environment["EWS_SNAPSHOT_DIR"] else { return }
    let base = URL(fileURLWithPath: folder, isDirectory: true)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    let (settings, reporting) = models()
    let local = SuiteSettingsPage(reporting: reporting, keyProbe: { .unknown }).environmentObject(settings)
    let known = SuiteSettingsContent(text: SuiteSettingsText(serverFacts()))
        .padding(EdgeInsets(top: 28, leading: 30, bottom: 24, trailing: 16))
        .background(Palette.suitePage)
        .environmentObject(settings)
    try write(local, dark: false, to: base.appendingPathComponent("settings-page-local-light.png"))
    try write(local, dark: true, to: base.appendingPathComponent("settings-page-local-dark.png"))
    try write(known, dark: false, to: base.appendingPathComponent("settings-page-server-light.png"))
    try write(known, dark: true, to: base.appendingPathComponent("settings-page-server-dark.png"))
}
