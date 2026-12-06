import AppKit
import ApplicationServices
import OSLog
import VHSpacesCore

// Stub entry point. The menu bar app replaces this in #4.
//
// Modes, started with `open VHSpaces.app --args <mode>`:
//   --run --allow <bundle-id,...> [--dry-run] [--gaps N]
//                                  keep the allowed apps' windows tiled (the window manager);
//                                  inspect it with `vhspaces debug-state`
//   --close-window <id> / --minimize-window <id>   dev: act on a window like the user would

let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "app")

// Asking with the prompt option makes macOS show its permission dialog and add VHSpaces to
// System Settings → Privacy & Security → Accessibility, so the user only flips the switch.
// The key is spelled out: Swift 6 rejects the C global `kAXTrustedCheckOptionPrompt` as shared
// mutable state. Its value is the documented constant string below.
let promptKey = "AXTrustedCheckOptionPrompt"
let trusted = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
let path = Bundle.main.bundlePath

logger.notice(
    "\(VHSpacesInfo.versionLine, privacy: .public) stub: accessibility trusted=\(trusted, privacy: .public) path=\(path, privacy: .public)"
)
print("\(VHSpacesInfo.versionLine) accessibility trusted=\(trusted) path=\(path)")

let arguments = Array(CommandLine.arguments.dropFirst())
if trusted, let mode = arguments.first {
    MainActor.assumeIsolated {
        if mode == "--run" {
            guard let options = RunMode.Options.parse(Array(arguments.dropFirst())) else {
                logger.error(
                    "--run needs --allow <bundle-id,...> (or VHSPACES_ALLOW) until the safety rails (#5) land"
                )
                exit(64)
            }
            RunMode(options: options).run()
        }
        DevCommands.run(mode: mode, arguments: Array(arguments.dropFirst()))
    }
}
