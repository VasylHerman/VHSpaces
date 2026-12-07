// Test tool, not part of VHSpaces.app: `display-mirror on` mirrors every other display onto the
// main one, which macOS then reports as a single display, as if the others were unplugged;
// `display-mirror off` undoes it. Public CoreGraphics API, for this login session only.
// Built and run on the test Mac by `mise run remote:unplug`.
import CoreGraphics
import Foundation

var ids = [CGDirectDisplayID](repeating: 0, count: 16)
var count: UInt32 = 0
CGGetOnlineDisplayList(16, &ids, &count)
let main = CGMainDisplayID()
let others = ids.prefix(Int(count)).filter { $0 != main }
let on = CommandLine.arguments.dropFirst().first == "on"
var config: CGDisplayConfigRef?
guard CGBeginDisplayConfiguration(&config) == .success, let config else { exit(1) }
for id in others { CGConfigureDisplayMirrorOfDisplay(config, id, on ? main : kCGNullDirectDisplay) }
let result = CGCompleteDisplayConfiguration(config, .forSession)
print("mirror \(on ? "on" : "off"): displays \(others) -> \(result == .success ? "ok" : "error \(result.rawValue)")")
exit(result == .success ? 0 : 1)
