import ApplicationServices
import OSLog
import VHSpacesCore

// Stub entry point. The menu bar app replaces this in #4.
// For now it reports whether the Accessibility permission is granted, so we can check that
// the permission survives rebuilds signed with the dev certificate (#2).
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
