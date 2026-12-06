import Foundation
import OSLog
import VHSpacesCore

/// Development modes for testing on the test Mac: act on a window the way the user would, so
/// the running window manager reacts to it. `osascript` over SSH is blocked by the Automation
/// permission, so these stand in for clicking.
@MainActor
enum DevCommands {
    private static let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ax")

    static func run(mode: String, arguments: [String]) {
        guard ["--close-window", "--minimize-window"].contains(mode),
            let raw = arguments.first.flatMap(UInt32.init)
        else {
            logger.error("usage: --close-window <id> | --minimize-window <id>")
            return
        }
        let system = AccessibilityWindowSystem()
        let id = WindowID(raw)
        do {
            if mode == "--close-window" {
                try system.close(id)
            } else {
                try system.setMinimized(id, true)
            }
            logger.notice("\(mode, privacy: .public) \(id, privacy: .public): done")
        } catch {
            logger.error(
                "\(mode, privacy: .public) \(id, privacy: .public): \(String(describing: error), privacy: .public)"
            )
        }
    }
}
