import ServiceManagement

/// Start of the app when the user logs in. Behind a protocol so tests do not touch
/// the real login items of the Mac.
@MainActor
protocol LoginItem {
    var isEnabled: Bool { get }
    /// macOS wants the user to allow the app in System Settings first.
    var needsApproval: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

/// The real thing: the app itself as a login item (macOS 13 and later).
@MainActor
struct SystemLoginItem: LoginItem {
    private var service: SMAppService { .mainApp }

    var isEnabled: Bool {
        service.status == .enabled
    }

    var needsApproval: Bool {
        service.status == .requiresApproval
    }

    func setEnabled(_ enabled: Bool) throws {
        guard enabled else {
            try service.unregister()
            return
        }
        try service.register()
    }
}
