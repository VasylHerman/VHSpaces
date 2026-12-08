// vhspaces-check: the smoke check `mise run remote:check` runs on the test Mac. A development
// tool, never bundled: it drives VHSpaces.app from outside, like a user would (`open`, System
// Events, the app's socket), because the app has no test hooks. It starts the app with a
// temporary config and only TextEdit allowed, and puts the real config and the app back at the
// end, plugs mirrored displays back, also when a step fails, the SSH connection drops or it gets SIGINT or SIGTERM.
import Dispatch
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
// `vhspaces-check mirror on|off`: only the display mirroring, for `mise run remote:unplug`.
if CommandLine.arguments.dropFirst().first == "mirror" {
    exit(mirrorDisplays(CommandLine.arguments.dropFirst(2).first == "on") ? 0 : 1)
}
let setup = Setup.current()
let cleanup = Cleanup(setup)

let signalSources = cleanUpOnSignals(cleanup)

/// The value after `--name`, such as `--minutes 60`.
func option(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    return arguments.firstIndex(of: name).flatMap {
        arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
    }
}

let failures: Int
if CommandLine.arguments.contains("--soak") {
    let check = SoakCheck(
        setup, cleanup: cleanup, minutes: option("--minutes").flatMap(Int.init) ?? 60,
        seed: option("--seed").flatMap(UInt64.init) ?? UInt64(Date().timeIntervalSince1970),
        mixed: CommandLine.arguments.contains("--mixed"))
    check.run()
    failures = check.failures
} else if CommandLine.arguments.contains("--apps") {
    let check = AppsCheck(setup, cleanup: cleanup)
    check.run()
    failures = check.failures
} else {
    let check = Check(setup, cleanup: cleanup)
    check.run()
    failures = check.failures
}
cleanup.perform()
print()
if failures > 0 {
    print("remote:check: \(failures) failed")
    exit(1)
}
print("remote:check: passed")
withExtendedLifetime(signalSources) {}
