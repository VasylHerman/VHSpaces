import OSLog
import ServiceManagement
import VHSpacesCore

/// Launch at login, through the system's login items (System Settings → General → Login Items).
@MainActor
enum LoginItem {
    private static let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "app")

    /// `enabled`, `requiresApproval` (turned off in System Settings), `notRegistered` or `notFound`.
    static var status: String {
        switch SMAppService.mainApp.status {
        case .enabled: "enabled"
        case .requiresApproval: "requiresApproval"
        case .notRegistered: "notRegistered"
        case .notFound: "notFound"
        @unknown default: "unknown"
        }
    }

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// Turn it on or off. In System Settings the user can still turn it off; then it needs
    /// approval there, and the menu opens that page.
    static func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            logger.notice(
                "launch at login \(enabled ? "on" : "off", privacy: .public): \(status, privacy: .public)")
        } catch {
            logger.error(
                "launch at login \(enabled ? "on" : "off", privacy: .public) failed: \(error, privacy: .public)"
            )
        }
    }

    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
