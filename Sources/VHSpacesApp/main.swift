import AppKit
import ApplicationServices
import OSLog
import VHSpacesCore

// Entry point. Without a mode it is the menu bar app (window manager). The one other mode is
// for recovery, started with `open VHSpaces.app --args <mode>`:
//   [--allow <bundle-id,...>] [--dry-run] [--gaps N]
//                                  the menu bar app (also `--run [options]`); `--allow` limits
//                                  it to those apps, for development; inspect with
//                                  `vhspaces debug-state`
//   --restore-windows [--allow <bundle-id,...>] [--dry-run]
//                                  bring the managed apps' off-screen windows back, then exit
//                                  (what a crashed VHSpaces turns into)

let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "app")

var arguments = Array(CommandLine.arguments.dropFirst())
let modes: Set = ["--restore-windows"]
let mode = arguments.first.flatMap { modes.contains($0) ? $0 : nil }
if arguments.first == "--run" {
    arguments.removeFirst()
}
let prompt = mode == nil

// The menu bar app asks with the prompt option: macOS shows its permission dialog and adds
// VHSpaces to System Settings → Privacy & Security → Accessibility, so the user only flips the
// switch. The key is spelled out: Swift 6 rejects the C global `kAXTrustedCheckOptionPrompt` as
// shared mutable state. Its value is the documented constant string below.
let promptKey = "AXTrustedCheckOptionPrompt"
let trusted = AXIsProcessTrustedWithOptions([promptKey: prompt] as CFDictionary)
let path = Bundle.main.bundlePath
logger.notice(
    "\(VHSpacesInfo.versionLine, privacy: .public) mode=\(mode ?? "app", privacy: .public) accessibility trusted=\(trusted, privacy: .public) path=\(path, privacy: .public)"
)

MainActor.assumeIsolated {
    guard let mode else {
        guard let options = AppController.Options.parse(arguments) else {
            logger.error("unknown arguments: \(arguments.joined(separator: " "), privacy: .public)")
            exit(64)
        }
        // Works without the permission: the menu explains it and VHSpaces starts once granted.
        AppController(options: options).run()
    }
    guard trusted else {
        // Started from a shell, macOS checks the shell's permission, not the app's: use `open`.
        logger.error(
            "\(mode, privacy: .public) needs the Accessibility permission; start the app with `open`, not from a shell"
        )
        FileHandle.standardError.write(Data("VHSpaces: no Accessibility permission\n".utf8))
        exit(77)  // EX_NOPERM
    }
    let rest = Array(arguments.dropFirst())
    guard let options = AppController.Options.parse(rest) else {
        logger.error("unknown arguments: \(rest.joined(separator: " "), privacy: .public)")
        exit(64)
    }
    AppController.restoreWindows(options: options)
}
