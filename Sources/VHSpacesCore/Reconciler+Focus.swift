import Foundation

// Focus: following the system's focus and clicks, and moving the mouse with it.
extension Reconciler {
    /// Focus moved to a window on another display: its workspace becomes the current one.
    /// Focus moved to a window on a hidden workspace: show that workspace, like i3.
    func followFocus(_ seen: ReconcileSnapshot, into result: inout ReconcileResult) {
        if let focused = seen.focused, focused != lastSeenFocus, !workspace.holds(focused),
            let space = workspaceOf(focused) ?? attached[focused].flatMap({ workspace(named: $0) })
                ?? setAside[focused].flatMap({ $0.fullscreen ? workspace(creating: $0.workspace) : nil })
        {
            // Current first, then shown: the menu bar gets one status change, not two.
            let hidden = !isShown(space)
            workspace = space
            if hidden { place(space) }
            result.switchedTo = space.name
        }
        lastSeenFocus = seen.focused
    }

    /// macOS focuses a window on another display while no window of the current workspace has
    /// focus (none was focused there, or its last one moved away): that window's workspace
    /// becomes the current one. Returns the window, nil when this does not apply.
    @discardableResult
    public func followSystemFocus() -> WindowID? {
        guard !isPaused, lastFocused == nil, let focused = system.focusedWindowID(),
            !workspace.holds(focused), let space = workspaceOf(focused), isShown(space)
        else { return nil }
        workspace = space
        if space.contains(focused) { focusMemory[space.name] = focused }
        lastSeenFocus = focused
        return focused
    }

    /// The user clicked at `point` (a mouse button went up there): the workspace of that display
    /// becomes the current one, also for a click on its desktop or on a window that already has
    /// focus, which macOS reports no event for. Focus itself is left to macOS.
    public func click(at point: Point) {
        // The end of a drag: what the user waits for starts now, not at the last move.
        if needsReconcile, !pendingUrgent { pendingSince = clock.now }
        guard !isPaused, let display = displays.first(where: { $0.frame.contains(point) }),
            display.workspace != workspace.name, let space = workspace(named: display.workspace)
        else { return }
        let focused = system.focusedWindowID()
        // A window of the current workspace that reaches onto the other display (floating).
        if let focused, workspace.holds(focused), known[focused]?.frame.contains(point) == true { return }
        workspace = space
        if let focused, space.contains(focused) { focusMemory[space.name] = focused }
        lastSeenFocus = focused
    }

    /// A command focuses `window` on another display: its workspace becomes the current one right
    /// away, as the focus event would make it, so the command ends on that display.
    public func focusing(_ window: WindowID) {
        guard !isPaused, !workspace.holds(window), let space = workspaceOf(window), isShown(space)
        else { return }
        workspace = space
    }

    /// `move-mouse`: the middle of the display with focus, or of the focused window, unless the
    /// pointer is there already (on that display, or inside that window).
    public func moveMouse(to target: MouseTarget) {
        guard !isPaused, !dryRun else { return }
        let mouse = system.mouseLocation()
        switch target {
        case .monitorLazyCenter:
            guard let now = currentDisplay else { return }
            let nearest = displays.map(\.frame).min { $0.distance(to: mouse) < $1.distance(to: mouse) }
            if nearest != now { system.moveMouse(to: now.center) }
        case .windowLazyCenter:
            guard let focused = system.focusedWindowID(),
                let frame = system.windows().first(where: { $0.id == focused })?.frame
            else { return }
            if !frame.contains(mouse) { system.moveMouse(to: frame.center) }
        }
    }

    /// After a command: if focus went to another display than `before`, move the mouse pointer to
    /// the middle of it, unless the pointer is on it already (or on its menu bar or Dock, which
    /// are closest to it). Clicks therefore never move the pointer.
    public func moveMouse(ifFocusLeft before: Rect?) {
        guard mouseFollowsFocus, !isPaused, !dryRun, let now = currentDisplay, now != before else { return }
        let mouse = system.mouseLocation()
        let nearest = displays.map(\.frame).min { $0.distance(to: mouse) < $1.distance(to: mouse) }
        guard nearest != now else { return }
        system.moveMouse(to: now.center)
    }

    /// The most recently focused window of the current workspace.
    public var lastFocused: WindowID? {
        focusMemory[workspace.name].flatMap { workspace.contains($0) ? $0 : nil }
    }
}
