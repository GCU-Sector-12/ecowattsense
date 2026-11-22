// Skeleton for the red run.
import Foundation

enum SettingsWindow {
    static let pageRequested = Notification.Name("x")
    @MainActor static func request(_ page: SettingsPage, defaults: UserDefaults, center: NotificationCenter) {}
    static func page(from note: Notification) -> SettingsPage? { nil }
}
