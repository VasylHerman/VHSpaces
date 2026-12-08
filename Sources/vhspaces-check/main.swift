// vhspaces-check: the smoke check `mise run remote:check` runs on the test Mac. A development
// tool, never bundled: it drives VHSpaces.app from outside, like a user would (`open`, System
// Events, the app's socket), because the app has no test hooks. It starts the app with a
// temporary config and only TextEdit allowed, and puts the real config and the app back at the
// end, also when a step fails, the SSH connection drops or it gets SIGINT or SIGTERM.
import Dispatch
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let setup = Setup.current()
let cleanup = Cleanup(setup)

let signalSources = cleanUpOnSignals(cleanup)

let check = Check(setup, cleanup: cleanup)
check.run()
cleanup.perform()
print()
if check.failures > 0 {
    print("remote:check: \(check.failures) failed")
    exit(1)
}
print("remote:check: passed")
withExtendedLifetime(signalSources) {}
