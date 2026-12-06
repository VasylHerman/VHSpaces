import Carbon
import CoreGraphics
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
        if mode == "--press-panic-hotkey" {
            return pressPanicHotKey()
        }
        if mode == "--screenshot" {
            return screenshot(arguments)
        }
        guard ["--close-window", "--minimize-window", "--move-window"].contains(mode),
            let raw = arguments.first.flatMap(UInt32.init)
        else {
            logger.error("usage: --close-window <id> | --minimize-window <id> | --move-window <id> <x> <y>")
            return
        }
        let system = AccessibilityWindowSystem()
        let id = WindowID(raw)
        do {
            switch mode {
            case "--close-window":
                try system.close(id)
            case "--minimize-window":
                try system.setMinimized(id, true)
            default:
                // Keeps the size; e.g. `--move-window 249 1490 880` parks it in the corner.
                guard arguments.count == 3, let x = Double(arguments[1]), let y = Double(arguments[2]),
                    let window = system.windows().first(where: { $0.id == id })
                else {
                    logger.error("usage: --move-window <id> <x> <y>")
                    return
                }
                try system.setFrame(Rect(origin: Point(x: x, y: y), size: window.frame.size), of: id)
            }
            logger.notice("\(mode, privacy: .public) \(id, privacy: .public): done")
        } catch {
            logger.error(
                "\(mode, privacy: .public) \(id, privacy: .public): \(String(describing: error), privacy: .public)"
            )
        }
    }

    /// Post ctrl-alt-cmd-escape as if typed on the keyboard, to test the panic hotkey on the
    /// test Mac over SSH. Needs the Accessibility permission, which VHSpaces has.
    private static func pressPanicHotKey() {
        let escape = CGKeyCode(kVK_Escape)
        let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: escape, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
        logger.notice("--press-panic-hotkey: posted ctrl-alt-cmd-escape")
    }

    /// `--screenshot <file> [x,y,w,h]`: capture the screen (or a rect in points) on the test Mac.
    /// Run through `screencapture` as a child of VHSpaces, so macOS checks VHSpaces' Screen
    /// Recording permission, not SSH's. The first run makes macOS ask for it.
    private static func screenshot(_ arguments: [String]) {
        guard let file = arguments.first else {
            logger.error("usage: --screenshot <file> [x,y,w,h]")
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x"] + (arguments.count > 1 ? ["-R", arguments[1]] : []) + [file]
        do {
            try process.run()
            process.waitUntilExit()
            logger.notice("--screenshot \(file, privacy: .public): exit \(process.terminationStatus)")
        } catch {
            logger.error("--screenshot: \(error.localizedDescription, privacy: .public)")
        }
    }
}
