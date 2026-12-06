// Bringing windows back on screen.
//
// VHSpaces parks the windows of hidden workspaces off screen (see `Parking`). Whatever happens (Quit, a signal,
// the panic hotkey, a crash), every managed window must end up where the user can reach it.
// This only moves windows that cannot be reached, so running it when nothing is hidden writes
// nothing, and windows on other displays stay where they are.

/// What a rescue did.
public struct RescueResult: Hashable, Sendable {
    /// Windows moved back on screen, and where to.
    public var moved: [WindowID: Rect] = [:]
    public var failures: [WindowID: WindowSystemError] = [:]

    public init() {}
}

public enum WindowRescue {
    /// How much of a window's top edge must be on a display for the user to grab it.
    public static let minimumGrip = Size(width: 100, height: 20)

    /// Whether the user can reach the window: enough of its top strip (where the title bar is)
    /// is on one of the displays.
    public static func isReachable(_ frame: Rect, on screens: [Rect]) -> Bool {
        let strip = Rect(x: frame.minX, y: frame.minY, width: frame.width, height: min(frame.height, 40))
        let width = min(minimumGrip.width, frame.width)
        let height = min(minimumGrip.height, strip.height)
        return screens.contains { screen in
            guard let visible = strip.intersection(screen) else { return false }
            return visible.width >= width && visible.height >= height
        }
    }

    /// The nearest frame that lies entirely inside `screen`, shrunk if it does not fit.
    public static func frame(_ frame: Rect, movedInto screen: Rect) -> Rect {
        let width = min(frame.width, screen.width)
        let height = min(frame.height, screen.height)
        return Rect(
            x: min(max(frame.minX, screen.minX), screen.maxX - width),
            y: min(max(frame.minY, screen.minY), screen.maxY - height),
            width: width,
            height: height
        )
    }

    /// Move every window that `include` selects and the user cannot reach onto the main display.
    /// Minimized and fullscreen windows are left alone: macOS shows them itself.
    @MainActor
    @discardableResult
    public static func run(
        _ system: any WindowSystem, including include: (WindowInfo) -> Bool, dryRun: Bool = false
    ) -> RescueResult {
        var result = RescueResult()
        let screens = system.visibleFrames()
        let main = system.visibleFrame()
        for window in system.windows()
        where include(window) && !window.isMinimized && !window.isFullscreen
            && !isReachable(window.frame, on: screens)
        {
            let target = frame(window.frame, movedInto: main)
            result.moved[window.id] = target
            if dryRun { continue }
            do {
                try system.setFrame(target, of: window.id)
            } catch {
                result.failures[window.id] = error
            }
        }
        return result
    }
}
