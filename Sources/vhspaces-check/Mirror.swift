import CoreGraphics

/// Mirrors every other display onto the main one, which macOS then reports as a single display,
/// as if the others were unplugged; `false` undoes it. Public CoreGraphics API, for this login
/// session only. Used by the check and by `mise run remote:unplug` (`vhspaces-check mirror on`).
@discardableResult
func mirrorDisplays(_ on: Bool) -> Bool {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    CGGetOnlineDisplayList(16, &ids, &count)
    let main = CGMainDisplayID()
    let others = ids.prefix(Int(count)).filter { $0 != main }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
    for id in others {
        CGConfigureDisplayMirrorOfDisplay(config, id, on ? main : kCGNullDirectDisplay)
    }
    let result = CGCompleteDisplayConfiguration(config, .forSession)
    print(
        "mirror \(on ? "on" : "off"): displays \(others) -> \(result == .success ? "ok" : "error \(result.rawValue)")"
    )
    return result == .success
}
