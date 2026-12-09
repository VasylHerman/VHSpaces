import Foundation

// Workspaces: finding, making and switching them, and moving windows between them.
extension Reconciler {
    /// The workspaces for the menu: the fixed ones in their order, then the others that have
    /// windows or are on a display, by name; each with its apps, the current one and its display.
    public var workspaceList: [WorkspaceEntry] {
        let listed = fixed.compactMap { workspace(named: $0) }
        let others = workspaces.filter { space in
            !listed.contains { $0 === space }
                && (!space.hasNoWindows || isShown(space) || space === workspace)
        }
        .sorted { Self.byName($0.name, $1.name) }
        return (listed + others).map { space in
            let names = Set((space.windowIDs + space.floating).compactMap { known[$0]?.app.name })
            return WorkspaceEntry(
                name: space.name,
                apps: names.filter { !$0.isEmpty }.sorted(by: Self.byName),
                isCurrent: space === workspace,
                display: display(of: space)?.frame)
        }
    }

    /// Alphabetical ignoring case, then by case so the order is stable.
    static func byName(_ a: String, _ b: String) -> Bool {
        (a.lowercased(), a) < (b.lowercased(), b)
    }

    /// The workspace before or after the current one in the menu's list, going round with
    /// `wrapAround`; nil at the end of the list.
    public func workspaceName(after next: Bool, wrapAround: Bool) -> String? {
        let names = workspaceList.map(\.name)
        guard let here = names.firstIndex(of: workspace.name), names.count > 1 else { return nil }
        let index = here + (next ? 1 : -1)
        if names.indices.contains(index) { return names[index] }
        return wrapAround ? names[(index + names.count) % names.count] : nil
    }

    public func workspace(named name: String) -> Workspace? {
        workspaces.first { Self.sameName($0.name, name) }
    }

    /// A new empty workspace named by the smallest number no workspace has and `taken` does not
    /// hold, for a display when every workspace is already on one.
    func newWorkspace(avoiding taken: [String?]) -> Workspace {
        let used = Set(workspaces.map { $0.name.lowercased() } + taken.compactMap { $0?.lowercased() })
        let number = (1...).first { !used.contains(String($0)) } ?? 1
        return workspace(creating: String(number))
    }

    /// Names are matched without regard to case, like i3.
    static func sameName(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }

    /// The workspace with that name, created (empty, after the others) if there is none.
    @discardableResult
    public func workspace(creating name: String) -> Workspace {
        if let existing = workspace(named: name) { return existing }
        let space = Workspace(name: name)
        workspaces.append(space)
        return space
    }

    /// Set the workspaces that always exist, in this order (config `workspaces`). A workspace
    /// that is no longer in the list stays while it has windows or is shown.
    public func setFixed(_ names: [String]) {
        fixed = names
        let listed = names.map { workspace(creating: $0) }
        workspaces = listed + workspaces.filter { space in !listed.contains { $0 === space } }
        removeUnusedWorkspaces()
    }

    /// Remove the workspaces that are not fixed, have no windows and are not on a display.
    func removeUnusedWorkspaces() {
        workspaces.removeAll { space in
            space !== workspace && space.hasNoWindows && !isShown(space)
                && !fixed.contains { Self.sameName($0, space.name) }
                && !attached.values.contains { Self.sameName($0, space.name) }
                && !setAside.values.contains { $0.fullscreen && Self.sameName($0.workspace, space.name) }
        }
    }

    /// A window of `space` in native fullscreen, on a Space of its own.
    func fullscreenWindow(of space: Workspace) -> WindowID? {
        setAside.filter { $0.value.fullscreen && Self.sameName($0.value.workspace, space.name) }
            .min { $0.value.order < $1.value.order }?.key
    }

    /// The workspace a window is on, tiled or floating.
    public func workspaceOf(_ window: WindowID) -> Workspace? {
        workspaces.first { $0.holds(window) }
    }

    /// Show a workspace and focus the window that had focus there last. A workspace on another
    /// display just gets focus; a hidden one comes back on the display it was last shown on (the
    /// main one if it was never shown or that display is gone) and gets focus there. The
    /// workspace it replaces is parked. Nothing happens if it is the current one.
    @discardableResult
    public func show(_ name: String) -> ReconcileResult {
        guard !isPaused else { return ReconcileResult() }
        let space = workspace(creating: name)
        guard space !== workspace else { return ReconcileResult() }
        // Current first, then shown: the menu bar gets one status change, not two.
        let hidden = !isShown(space)
        workspace = space
        if hidden { place(space) }
        // A workspace with only a window in native fullscreen: focusing it shows its Space.
        // The window focused there last, even one in native fullscreen: focusing it shows its Space.
        let target =
            focusMemory[space.name].flatMap { setAside[$0]?.fullscreen == true ? $0 : nil } ?? lastFocused
            ?? space.windowIDs.first ?? space.floating.first ?? fullscreenWindow(of: space)
        // The window focused now is about to be hidden: that is not focus moving to a hidden
        // window, so the reconcile must not switch back to it.
        lastSeenFocus = system.focusedWindowID()
        var result = layOut()
        result.switchedTo = space.name
        if let target, !dryRun {
            try? system.focus(target)
        }
        return result
    }

    /// Send a window to another workspace, where it is parked unless that workspace is on another
    /// display; focus moves to its neighbour. With `follow`, the window keeps focus and its new
    /// workspace becomes the current one (`move` across displays).
    @discardableResult
    public func move(_ window: WindowID, toWorkspace name: String, follow: Bool = false) -> ReconcileResult {
        guard !isPaused, let source = workspaceOf(window) else { return ReconcileResult() }
        let target = workspace(creating: name)
        guard source !== target else { return ReconcileResult() }
        let order = source.windowIDs
        let index = order.firstIndex(of: window) ?? 0
        let neighbour =
            order.filter { $0 != window }.dropFirst(max(0, index - 1)).first
            ?? order.first { $0 != window }
        if source.floating.contains(window) {
            source.removeFloating(window)
            target.addFloating(window)
            let result = layOut()
            if source === workspace, let neighbour = lastFocused ?? neighbour, !dryRun {
                lastSeenFocus = neighbour
                try? system.focus(neighbour)
            }
            return result
        }
        source.remove(window)
        prepare(target)
        target.insert(
            window,
            after: focusMemory[target.name].flatMap { target.contains($0) ? $0 : nil }
                ?? target.windowIDs.last)
        focusMemory[target.name] = window
        if focusMemory[source.name] == window { focusMemory[source.name] = neighbour }
        // The last window of the current workspace went to another display: macOS keeps it
        // focused, so its workspace becomes the current one, as if `follow` was given.
        let keepsFocus =
            source === workspace && source.hasNoWindows && system.focusedWindowID() == window
        if follow || keepsFocus, isShown(target) {
            workspace = target
            lastSeenFocus = window
            var result = layOut()
            result.switchedTo = target.name
            if !dryRun { try? system.focus(window) }
            return result
        }
        let result = layOut()
        if source === workspace, let neighbour, !dryRun {
            lastSeenFocus = neighbour
            try? system.focus(neighbour)
        }
        return result
    }

    /// Bring a workspace to the display with focus and make it the current one. If another
    /// display shows it, that display gets the first empty workspace (the current one if every
    /// other workspace has windows). A hidden workspace is just shown, like `show`.
    @discardableResult
    public func summon(_ name: String) -> ReconcileResult {
        guard !isPaused else { return ReconcileResult() }
        // A pinned workspace is not pulled away from its display: it just gets focus there.
        if pinnedDisplay(name) != nil { return show(name) }
        let space = workspace(creating: name)
        guard space !== workspace else { return ReconcileResult() }
        guard let here = displays.firstIndex(where: { $0.workspace == workspace.name }),
            let there = displays.firstIndex(where: { $0.workspace == space.name })
        else { return show(space.name) }
        var next = displays
        next[here].workspace = space.name
        next[there].workspace = filler(for: next, otherwise: workspace.name)
        relocate(space, from: displays[there].frame, to: displays[here].frame)
        displays = next
        return switchTo(space, keepFocus: false)
    }

    /// Switch to the workspace that was current before this one, like `show`: focus its display if
    /// it is shown, else show it here. One that went away in the meantime comes back empty.
    @discardableResult
    public func backAndForth() -> ReconcileResult {
        guard let previous = previousWorkspace else { return ReconcileResult() }
        return show(previous)
    }

    /// An empty workspace about to get its first tiled window starts with the configured layout.
    func prepare(_ space: Workspace) {
        guard space.isEmpty else { return }
        let frame = display(of: space)?.frame ?? displays.first?.frame
        let wide = frame.map { $0.width >= $0.height } ?? true
        space.startEmpty(
            orientation: newWorkspaceOrientation ?? (wide ? .horizontal : .vertical),
            accordion: newWorkspaceAccordion)
    }

    /// Make `space` the current workspace after the displays changed and reconcile. Focus goes
    /// to the window last focused there, unless `keepFocus` (it moved with its workspace).
    func switchTo(_ space: Workspace, keepFocus: Bool) -> ReconcileResult {
        workspace = space
        let target = keepFocus ? nil : lastFocused ?? space.windowIDs.first
        lastSeenFocus = system.focusedWindowID()
        var result = layOut()
        result.switchedTo = space.name
        if let target, !dryRun {
            try? system.focus(target)
        }
        return result
    }
}
