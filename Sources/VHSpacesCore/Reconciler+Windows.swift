import Foundation

// Windows coming and going: set aside while minimized or hidden, brought back, added, floated, and
// dialogs and panels attached to their app's workspace.
extension Reconciler {
    /// Drops windows that are gone, unless their app is just not answering right now. Minimized
    /// windows and those of a hidden app are set aside, to come back to their place.
    func dropGone(_ seen: ReconcileSnapshot, into result: inout ReconcileResult) {
        for space in workspaces {
            let order = space.windowIDs
            for id in order where seen.current[id] == nil {
                if seen.isAway(id, app: known[id]?.app.pid), !seen.isFullscreenElsewhere(id) { continue }
                if seen.isHidden(id), let index = order.firstIndex(of: id) {
                    setAside[id] = SetAside(
                        workspace: space.name, after: order[..<index].reversed(),
                        before: Array(order[(index + 1)...]),
                        floating: false, fullscreen: seen.info(id)?.isFullscreen == true,
                        order: setAsideCount)
                    setAsideCount += 1
                }
                space.remove(id)
                known[id] = nil
                minimumSizes[id] = nil
                sizeGrids[id] = nil
                fullscreen[id] = nil
                accepted[id] = nil
                snapBacks[id] = nil
                inFlight[id] = nil
                result.removed.append(id)
                if !seen.isHidden(id) {
                    rescueIfParked(seen.existing[id], screens: seen.screens, into: &result)
                }
            }
            for id in space.floating where seen.current[id] == nil {
                if seen.isAway(id, app: known[id]?.app.pid), !seen.isFullscreenElsewhere(id) { continue }
                if seen.isHidden(id) {
                    setAside[id] = SetAside(
                        workspace: space.name, after: [], before: [], floating: true,
                        fullscreen: seen.info(id)?.isFullscreen == true, order: setAsideCount)
                    setAsideCount += 1
                }
                space.removeFloating(id)
                known[id] = nil
                minimumSizes[id] = nil
                sizeGrids[id] = nil
                fullscreen[id] = nil
                if !seen.isHidden(id) { floatingFrames[id] = nil }
                result.removed.append(id)
                if !seen.isHidden(id) {
                    rescueIfParked(seen.existing[id], screens: seen.screens, into: &result)
                }
            }
        }
    }

    /// Forgets set-aside windows that closed meanwhile; brings back the others whose app is
    /// shown again, to their workspace and place, before focus is followed.
    func bringBack(_ seen: ReconcileSnapshot, into result: inout ReconcileResult) {
        for id in setAside.keys where seen.info(id) == nil {
            setAside[id] = nil
            floatingFrames[id] = nil
        }
        let returning = setAside.filter { seen.current[$0.key] != nil }.sorted {
            $0.value.order < $1.value.order
        }
        for (id, aside) in returning {
            setAside[id] = nil
            // Its workspace keeps the layout it had, even if these windows were seen.all it held; only
            // a workspace made anew gets the default one.
            let existed = workspace(named: aside.workspace) != nil
            let space = workspace(creating: aside.workspace)
            if aside.floating {
                space.addFloating(id)
            } else {
                if !existed { prepare(space) }
                if let after = aside.after.first(where: space.contains) {
                    space.insert(id, after: after)
                } else if let before = aside.before.first(where: space.contains) {
                    space.insert(id, before: before)
                } else {
                    space.insert(id, after: space.windowIDs.last)
                }
            }
            result.added.append(id)
            // Focus may have reached it while it was still set aside: follow it now.
            if id == seen.focused { lastSeenFocus = nil }
        }
    }

    /// Lets go of dialogs and panels that closed, were minimized or are no longer managed.
    func dropClosedPanels(_ seen: ReconcileSnapshot, into result: inout ReconcileResult) {
        for id in attached.keys where seen.existing[id].map(isAttachable) != true {
            attached[id] = nil
            floatingFrames[id] = nil
            rescueIfParked(seen.existing[id], screens: seen.screens, into: &result)
        }
    }

    /// Adds new windows to the workspace of the display they opened on (the current one when
    /// that is unclear), next to its last focused window, in a stable order. A config rule can
    /// float the window or put it on another workspace (hidden, like i3).
    func addNew(_ seen: ReconcileSnapshot, into result: inout ReconcileResult) {
        // The last window added to each workspace: the next one goes after it.
        var anchors: [String: WindowID] = [:]
        for window in seen.managed.sorted(by: { $0.id < $1.id }) where workspaceOf(window.id) == nil {
            let opensOn = shownWorkspace(at: window.frame, screens: seen.screens) ?? workspace
            let rule = rule(window, opensOn.name)
            let space = rule?.workspace.map { workspace(creating: $0) } ?? opensOn
            if rule?.float == true {
                space.addFloating(window.id)
                floatingFrames[window.id] = window.frame
            } else {
                let last = focusMemory[space.name].flatMap { space.contains($0) ? $0 : nil }
                prepare(space)
                space.insert(window.id, after: anchors[space.name] ?? last ?? space.windowIDs.last)
                anchors[space.name] = window.id
            }
            result.added.append(window.id)
        }
        for window in seen.managed {
            known[window.id] = window
        }
    }

    /// A window in native fullscreen VHSpaces never saw on the desktop (it was in fullscreen when
    /// VHSpaces started) joins the workspace its rule names, else the current one: showing that
    /// workspace shows its Space.
    func adoptFullscreen(_ seen: ReconcileSnapshot) {
        let windows = (seen.all + seen.elsewhere.values).sorted { $0.id < $1.id }
        for window in windows
        where window.isFullscreen && window.kind == .standard && !window.isMinimized
            && !seen.hiddenApps.contains(window.app.pid) && shouldManage(window)
            && setAside[window.id] == nil && workspaceOf(window.id) == nil
        {
            let rule = rule(window, workspace.name)
            setAside[window.id] = SetAside(
                workspace: rule?.workspace ?? workspace.name, after: [], before: [],
                floating: rule?.float == true, fullscreen: true, order: setAsideCount)
            setAsideCount += 1
        }
    }

    /// A new dialog or panel belongs with its app's windows: on the workspace on screen if the
    /// app has a window there, else on the workspace of its window. An app with no windows on
    /// any workspace (a lone color picker) keeps its panels where they are.
    func attachPanels(_ seen: ReconcileSnapshot) {
        var appSpaces: [ProcessID: [Workspace]] = [:]
        for window in seen.managed {
            if let space = workspaceOf(window.id),
                !(appSpaces[window.app.pid] ?? []).contains(where: { $0 === space })
            {
                appSpaces[window.app.pid, default: []].append(space)
            }
        }
        for window in seen.all.sorted(by: { $0.id < $1.id })
        where attached[window.id] == nil && isAttachable(window) {
            guard let spaces = appSpaces[window.app.pid], let first = spaces.first else { continue }
            let space =
                spaces.contains { $0 === workspace } ? workspace : spaces.first(where: isShown) ?? first
            attached[window.id] = space.name
            if !Parking.isParked(window.frame, on: seen.screens) {
                floatingFrames[window.id] = window.frame
            }
        }
    }

    public func isFloating(_ window: WindowID) -> Bool {
        workspaceOf(window)?.floating.contains(window) ?? false
    }

    /// Take a tiled window out of the tree, where it keeps its frame and is never moved by the
    /// layout, or put a floating one back next to the last focused tiled window.
    @discardableResult
    public func toggleFloating(_ window: WindowID) -> ReconcileResult {
        guard !isPaused, let space = workspaceOf(window) else { return ReconcileResult() }
        if space.contains(window) {
            space.remove(window)
            space.addFloating(window)
            if let frame = lastSeen?.existing[window]?.frame
                ?? system.windows().first(where: { $0.id == window })?.frame
            {
                floatingFrames[window] = frame
            }
        } else {
            let anchor = focusMemory[space.name].flatMap { space.contains($0) ? $0 : nil }
            space.removeFloating(window)
            floatingFrames[window] = nil
            prepare(space)
            space.insert(window, after: anchor ?? space.windowIDs.last)
            focusMemory[space.name] = window
        }
        return layOut()
    }

    /// Apply the window rules again to `windows` (every window when nil), as when they opened:
    /// each goes to its rule's workspace (hidden, like a new window), or floats. Returns how many
    /// changed.
    @discardableResult
    public func applyRules(to windows: [WindowID]? = nil) -> Int {
        guard !isPaused else { return 0 }
        var changed = 0
        for id in windows ?? known.keys.sorted() {
            guard let info = known[id], let space = workspaceOf(id), let rule = rule(info, space.name) else {
                continue
            }
            if rule.float, space.contains(id) {
                toggleFloating(id)
                changed += 1
            }
            if let name = rule.workspace, !Self.sameName(name, space.name) {
                move(id, toWorkspace: name)
                changed += 1
            }
        }
        return changed
    }

    /// Show the apps again that have a window VHSpaces manages, if `unhidesHiddenApps`.
    func unhideIfManaged(_ apps: Set<ProcessID>) {
        guard unhidesHiddenApps, !isPaused, !dryRun, !apps.isEmpty else { return }
        let managed = Set(
            system.windows().filter { apps.contains($0.app.pid) && shouldManage($0) }.map(\.app.pid))
        for app in managed.sorted() { system.unhide(app) }
    }

    /// A dialog or panel of a managed app, which VHSpaces never tiles but hides with its workspace.
    private func isAttachable(_ window: WindowInfo) -> Bool {
        (window.kind == .dialog || window.kind == .floating) && !window.isMinimized && !window.isFullscreen
            && shouldManage(window)
    }

    /// A window VHSpaces stops managing (closed apps aside: a changed allowlist or rule) must not
    /// stay parked out of reach.
    private func rescueIfParked(_ window: WindowInfo?, screens: [Rect], into result: inout ReconcileResult) {
        guard let window, !window.isMinimized, !window.isFullscreen,
            Parking.isParked(window.frame, on: screens)
        else { return }
        let target = WindowRescue.frame(window.frame, movedInto: system.visibleFrame())
        result.writes[window.id] = target
        guard !dryRun else { return }
        do {
            try system.setFrame(target, of: window.id)
        } catch {
            result.failures[window.id] = error
        }
    }

    /// `fullscreen`: make the window fill its display, or put it back in the layout. Returns
    /// whether it is fullscreen now.
    @discardableResult
    public func setFullscreen(_ window: WindowID, _ on: Bool, noOuterGaps: Bool = false) -> Bool {
        guard !isPaused, let space = workspaceOf(window), space.contains(window) else { return false }
        if on {
            for other in space.windowIDs where other != window { fullscreen[other] = nil }
            fullscreen[window] = noOuterGaps
        } else {
            fullscreen[window] = nil
        }
        layOut()
        if on, !dryRun { try? system.focus(window) }  // on top of the others
        return on
    }
}
