// Where the windows of hidden workspaces wait.
//
// macOS has no API to hide one window of an app, so VHSpaces moves them off screen: to a bottom
// corner of the main display, with a single point still on screen (macOS may push a window that
// is fully off screen back). That is far less than `WindowRescue.minimumGrip`, so a parked window
// counts as unreachable, and every way of stopping VHSpaces brings it back.
//
// The corner is one where the window covers no other display. A window that lands mostly on
// another display moves there, and apps redraw it for that display's scale, which makes hiding
// and showing workspaces several times slower. So with a display to the right of the main one,
// windows park at its bottom-left corner instead.
//
// macOS may not put the window exactly there: it keeps the top of a window above the Dock, so
// the window can end up higher. It is still unreachable, and that is what "parked" means.

public enum Parking {
    /// How much of a parked window stays on screen, in points.
    public static let visible = 1.0

    /// The frame of a parked window of `size`: its top-left or top-right corner just inside a
    /// bottom corner of the first screen (the main display) whose window would cover no other
    /// screen. Without such a corner, the bottom-right corner of the area all `screens` cover.
    public static func frame(for size: Size, on screens: [Rect]) -> Rect {
        for (index, screen) in screens.enumerated() {
            let others = screens.enumerated().filter { $0.offset != index }.map(\.element)
            let corners = [
                Rect(
                    x: screen.maxX - visible, y: screen.maxY - visible, width: size.width, height: size.height
                ),
                Rect(
                    x: screen.minX - size.width + visible, y: screen.maxY - visible, width: size.width,
                    height: size.height),
            ]
            if let free = corners.first(where: { corner in !others.contains { corner.intersects($0) } }) {
                return free
            }
        }
        let maxX = screens.map(\.maxX).max() ?? 0
        let maxY = screens.map(\.maxY).max() ?? 0
        return Rect(x: maxX - visible, y: maxY - visible, width: size.width, height: size.height)
    }

    /// Whether the window is out of the user's reach, wherever exactly macOS left it.
    public static func isParked(_ frame: Rect, on screens: [Rect]) -> Bool {
        !WindowRescue.isReachable(frame, on: screens)
    }
}
