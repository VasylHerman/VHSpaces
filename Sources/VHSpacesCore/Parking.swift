// Where the windows of hidden workspaces wait.
//
// macOS has no API to hide one window of an app, so VHSpaces moves them off screen: to the
// bottom-right corner of all displays, with a single point still on screen (macOS may push a
// window that is fully off screen back). That is far less than `WindowRescue.minimumGrip`, so a
// parked window counts as unreachable, and every way of stopping VHSpaces brings it back.
//
// macOS may not put the window exactly there: it keeps the top of a window above the Dock, so
// the window can end up higher. It is still unreachable, and that is what "parked" means.

public enum Parking {
    /// How much of a parked window stays on screen, in points.
    public static let visible = 1.0

    /// The frame of a parked window of `size`: its top-left corner just inside the bottom-right
    /// corner of the area all `screens` cover.
    public static func frame(for size: Size, on screens: [Rect]) -> Rect {
        let maxX = screens.map(\.maxX).max() ?? 0
        let maxY = screens.map(\.maxY).max() ?? 0
        return Rect(x: maxX - visible, y: maxY - visible, width: size.width, height: size.height)
    }

    /// Whether the window is out of the user's reach, wherever exactly macOS left it.
    public static func isParked(_ frame: Rect, on screens: [Rect]) -> Bool {
        !WindowRescue.isReachable(frame, on: screens)
    }
}
