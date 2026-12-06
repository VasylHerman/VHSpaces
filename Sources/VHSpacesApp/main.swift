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
//   --restore-windows --allow <bundle-id,...> [--dry-run]
//                                  bring the allowed apps' off-screen windows back, then exit
//                                  (what a crashed VHSpaces turns into)
//   --close-window <id> / --minimize-window <id> / --move-window <id> <x> <y>
//                                  dev: act on a window like the user would
//   --press-panic-hotkey           dev: type ctrl-alt-cmd-escape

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
if !trusted, let mode = arguments.first {
    // Started from a shell, macOS checks the shell's permission, not the app's: use `open`.
    logger.error(
        "\(mode, privacy: .public) needs the Accessibility permission; start the app with `open`, not from a shell"
    )
    FileHandle.standardError.write(Data("VHSpaces: no Accessibility permission\n".utf8))
    exit(77)  // EX_NOPERM
}
if let mode = arguments.first {
    MainActor.assumeIsolated {
        if mode == "--run" || mode == "--restore-windows" {
            guard let options = RunMode.Options.parse(Array(arguments.dropFirst())) else {
                logger.error(
                    "\(mode, privacy: .public) needs --allow <bundle-id,...> (or VHSPACES_ALLOW) until the menu bar app (#4) lands"
                )
                exit(64)
            }
            if mode == "--restore-windows" {
                RunMode.restoreWindows(options: options)
            }
            RunMode(options: options).run()
        }
        DevCommands.run(mode: mode, arguments: Array(arguments.dropFirst()))
    }
}
