// Keeps the tree and the real windows in step.
//
// Events only say that something changed; the reconciler then reads the current state from the
// window system and fixes the difference. That makes it robust against missed, merged or
// out-of-order events, and against its own frame writes coming back as moved/resized events:
// a reconcile with nothing to change writes nothing, so the loop settles.

/// How soon a reconcile should run after an event.
public enum ReconcileUrgency: Hashable, Sendable {
    /// Windows appeared, closed, were minimized or focused: re-tile right away.
    case now
    /// Windows were moved or resized: wait until the user stops dragging, then snap back.
    case settle
}

/// What one reconcile did.
public struct ReconcileResult: Hashable, Sendable {
    public var added: [WindowID] = []
    public var removed: [WindowID] = []
    /// Frames written (or, in dry-run mode, the frames that would have been written).
    public var writes: [WindowID: Rect] = [:]
    public var failures: [WindowID: WindowSystemError] = [:]
    /// Set when this reconcile showed another workspace: focus moved to a window on it.
    public var switchedTo: String?
    /// From the first event that asked for this reconcile to its end; nil if no event asked.
    public var latency: Duration?
    /// How long the reconcile itself took.
    public var duration: Duration = .zero
    /// How much of it went to listing the windows.
    public var listing: Duration = .zero

    public var isEmpty: Bool {
        added.isEmpty && removed.isEmpty && writes.isEmpty && failures.isEmpty && switchedTo == nil
    }

    public static func == (lhs: ReconcileResult, rhs: ReconcileResult) -> Bool {
        lhs.added == rhs.added && lhs.removed == rhs.removed && lhs.writes == rhs.writes
            && lhs.failures == rhs.failures && lhs.switchedTo == rhs.switchedTo
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(added)
        hasher.combine(removed)
    }
}

@MainActor
public final class Reconciler {
    public let system: any WindowSystem
    /// Workspaces 1 to 9, each with its own tree. Only the current one is on screen; the windows
    /// of the others are parked (see `Parking`).
    public let workspaces: [Workspace]
    /// The workspace on screen.
    public private(set) var workspace: Workspace
    public var gaps: Gaps
    /// Which windows VHSpaces manages. The allowlist and per-app rules plug in here.
    public var shouldManage: (WindowInfo) -> Bool
    /// The config rule for a new window: float it, or open it on another workspace.
    public var rule: (WindowInfo) -> WindowRule? = { _ in nil }
    /// Compute everything but never write frames.
    public var dryRun = false
    /// Asked to run `reconcile()` soon. The app coalesces requests into one reconcile per run
    /// loop turn (`.now`) or after a short pause (`.settle`). Unset in tests, which call
    /// `reconcileIfNeeded()` themselves.
    public var requestReconcile: ((ReconcileUrgency) -> Void)?
    /// Called after each reconcile that changed something.
    public var onReconcile: ((ReconcileResult) -> Void)?

    public private(set) var reconcileCount = 0
    /// While paused (VHSpaces disabled, or no Accessibility permission) events are ignored and
    /// nothing is written. `resume()` reconciles everything that changed in the meantime.
    public private(set) var isPaused = false
    public private(set) var needsReconcile = false
    /// When the first event since the last reconcile arrived.
    private var pendingSince: ContinuousClock.Instant?
    private let clock = ContinuousClock()

    /// Windows in the tree as last seen, so their app is known while it does not answer.
    private var known: [WindowID: WindowInfo] = [:]
    /// Frames an app insisted on: written `target`, app took `actual`. Not fought again.
    private var accepted: [WindowID: (target: Rect, actual: Rect)] = [:]
    /// The most recently focused window of each workspace, by name: new windows open next to
    /// it, and it gets focus when the workspace is shown again.
    private var focusMemory: [String: WindowID] = [:]
    /// Dialogs and panels (never tiled) of apps with windows on a workspace, by the workspace
    /// they belong to: hidden and shown with it, like floating windows. Sheets move with their
    /// window by themselves.
    public private(set) var attached: [WindowID: String] = [:]
    /// Where each floating or attached window was last seen on screen, to put it back there when its
    /// workspace is shown again.
    private var floatingFrames: [WindowID: Rect] = [:]
    /// The focused window as of the last reconcile, to notice when focus moves to a window on a
    /// hidden workspace (the user clicked it in the Dock or switched to its app).
    private var lastSeenFocus: WindowID?

    /// The most recently focused window of the current workspace.
    public var lastFocused: WindowID? {
        focusMemory[workspace.name].flatMap { workspace.contains($0) ? $0 : nil }
    }

    public init(
        system: any WindowSystem,
        workspace: Workspace,
        gaps: Gaps = .none,
        shouldManage: @escaping (WindowInfo) -> Bool = { _ in true }
    ) {
        self.system = system
        self.workspace = workspace
        workspaces = Command.workspaces.map { number in
            String(number) == workspace.name ? workspace : Workspace(name: String(number))
        }
        self.gaps = gaps
        self.shouldManage = shouldManage
    }

    /// Subscribe to window system events and tile what is there now.
    public func start() {
        system.onEvent = { [weak self] event in self?.handle(event) }
        needsReconcile = true
        reconcile()
    }

    public func pause() {
        isPaused = true
        needsReconcile = false
        pendingSince = nil
    }

    @discardableResult
    public func resume() -> ReconcileResult {
        isPaused = false
        needsReconcile = true
        return reconcile()
    }

    public func handle(_ event: WindowSystemEvent) {
        guard !isPaused else { return }
        if !needsReconcile || pendingSince == nil {
            pendingSince = clock.now
        }
        needsReconcile = true
        requestReconcile?(Self.urgency(of: event))
    }

    public static func urgency(of event: WindowSystemEvent) -> ReconcileUrgency {
        switch event {
        case .windowMoved, .windowResized: .settle
        default: .now
        }
    }

    /// Run a reconcile if an event asked for one since the last.
    @discardableResult
    public func reconcileIfNeeded() -> ReconcileResult? {
        needsReconcile ? reconcile() : nil
    }

    @discardableResult
    public func reconcile() -> ReconcileResult {
        guard !isPaused else { return ReconcileResult() }
        let start = clock.now
        let requestedAt = pendingSince
        needsReconcile = false
        pendingSince = nil
        reconcileCount += 1
        var result = ReconcileResult()

        let all = system.windows()
        result.listing = start.duration(to: clock.now)
        let hung = system.unresponsiveApps
        let managed = all.filter { $0.isTileable && shouldManage($0) }
        let current = Dictionary(managed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let focused = system.focusedWindowID()
        let screens = system.visibleFrames()
        let existing = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Drop windows that are gone, unless their app is just not answering right now.
        for space in workspaces {
            for id in space.windowIDs where current[id] == nil {
                if let app = known[id]?.app.pid, hung.contains(app) { continue }
                space.remove(id)
                known[id] = nil
                accepted[id] = nil
                result.removed.append(id)
                rescueIfParked(existing[id], screens: screens, into: &result)
            }
            for id in space.floating where current[id] == nil {
                if let app = known[id]?.app.pid, hung.contains(app) { continue }
                space.removeFloating(id)
                known[id] = nil
                floatingFrames[id] = nil
                result.removed.append(id)
                rescueIfParked(existing[id], screens: screens, into: &result)
            }
        }

        // Dialogs and panels that closed, were minimized or are no longer managed.
        for id in attached.keys where existing[id].map(isAttachable) != true {
            attached[id] = nil
            floatingFrames[id] = nil
            rescueIfParked(existing[id], screens: screens, into: &result)
        }

        // Focus moved to a window on a hidden workspace: show that workspace, like i3.
        if let focused, focused != lastSeenFocus, !workspace.holds(focused),
            let space = workspaceOf(focused) ?? attached[focused].flatMap({ workspace(named: $0) })
        {
            workspace = space
            result.switchedTo = space.name
        }
        lastSeenFocus = focused

        // Add new windows to the current workspace, next to the last focused one, in a stable order.
        var anchor = lastFocused ?? workspace.windowIDs.last
        // A config rule can float the window or put it on another workspace (hidden, like i3).
        for window in managed.sorted(by: { $0.id < $1.id }) where workspaceOf(window.id) == nil {
            let rule = rule(window)
            let space = rule?.workspace.flatMap { workspace(named: String($0)) } ?? workspace
            if rule?.float == true {
                space.addFloating(window.id)
                floatingFrames[window.id] = window.frame
            } else if space === workspace {
                workspace.insert(window.id, after: anchor)
                anchor = window.id
            } else {
                let last = focusMemory[space.name].flatMap { space.contains($0) ? $0 : nil }
                space.insert(window.id, after: last ?? space.windowIDs.last)
            }
            result.added.append(window.id)
        }
        for window in managed {
            known[window.id] = window
        }

        // A new dialog or panel belongs with its app's windows: on the workspace on screen if the
        // app has a window there, else on the workspace of its window. An app with no windows on
        // any workspace (a lone color picker) keeps its panels where they are.
        var appSpaces: [ProcessID: [Workspace]] = [:]
        for window in managed {
            if let space = workspaceOf(window.id),
                !(appSpaces[window.app.pid] ?? []).contains(where: { $0 === space })
            {
                appSpaces[window.app.pid, default: []].append(space)
            }
        }
        for window in all.sorted(by: { $0.id < $1.id })
        where attached[window.id] == nil && isAttachable(window) {
            guard let spaces = appSpaces[window.app.pid], let first = spaces.first else { continue }
            let space = spaces.contains { $0 === workspace } ? workspace : first
            attached[window.id] = space.name
            if !Parking.isParked(window.frame, on: screens) {
                floatingFrames[window.id] = window.frame
            }
        }
        if let focused, workspace.contains(focused) {
            focusMemory[workspace.name] = focused
        }

        // Write only frames that differ from where the window is: first lay out the workspace on
        // screen, then park the others, so the screen is never left empty in between.
        // Floating windows on screen are never moved, only remembered; coming back from a hidden
        // workspace, they return to where they were.
        let area = system.visibleFrame()
        var targets = workspace.layout(in: area, gaps: gaps)
        let attachedHere = attached.filter { $0.value == workspace.name }.keys.sorted()
        let attachedHidden = attached.filter { $0.value != workspace.name }.keys.sorted()
        for id in workspace.floating + attachedHere {
            guard let window = current[id] ?? existing[id] else { continue }
            if Parking.isParked(window.frame, on: screens) {
                targets[id] = floatingFrames[id] ?? WindowRescue.frame(window.frame, movedInto: area)
            } else {
                floatingFrames[id] = window.frame
            }
        }
        let hidden =
            workspaces.filter { $0 !== workspace }.flatMap { $0.windowIDs + $0.floating } + attachedHidden
        for id in hidden {
            guard let window = current[id] ?? existing[id] else { continue }
            targets[id] = Parking.frame(for: window.frame.size, on: screens)
        }
        for id in workspace.windowIDs + workspace.floating + attachedHere + hidden {
            guard let target = targets[id], let window = current[id] ?? existing[id] else { continue }
            if isSettled(window.frame, target: target, id: id) { continue }
            result.writes[id] = target
            if dryRun { continue }
            do {
                let actual = try system.setFrame(target, of: id)
                if !actual.isClose(to: target) {
                    accepted[id] = (target, actual)  // minimum size or similar: accept it
                } else {
                    accepted[id] = nil
                }
            } catch {
                result.failures[id] = error
            }
        }

        // Not in a `defer`: a defer runs after the return value is copied, so its changes to
        // `result` would never reach the caller.
        let end = clock.now
        result.duration = start.duration(to: end)
        result.latency = requestedAt.map { $0.duration(to: end) }
        if !result.isEmpty {
            onReconcile?(result)
        }
        return result
    }

    // MARK: - Workspaces

    public func workspace(named name: String) -> Workspace? {
        workspaces.first { $0.name == name }
    }

    /// The workspace a window is on, tiled or floating.
    public func workspaceOf(_ window: WindowID) -> Workspace? {
        workspaces.first { $0.holds(window) }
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
            if let frame = system.windows().first(where: { $0.id == window })?.frame {
                floatingFrames[window] = frame
            }
        } else {
            let anchor = focusMemory[space.name].flatMap { space.contains($0) ? $0 : nil }
            space.removeFloating(window)
            floatingFrames[window] = nil
            space.insert(window, after: anchor ?? space.windowIDs.last)
            focusMemory[space.name] = window
        }
        return reconcile()
    }

    /// Show a workspace: lay it out, park the windows of the one on screen, and focus the window
    /// that had focus there last. Nothing happens if it is already on screen.
    @discardableResult
    public func show(_ name: String) -> ReconcileResult {
        guard !isPaused, let space = workspace(named: name), space !== workspace else {
            return ReconcileResult()
        }
        workspace = space
        let target = lastFocused ?? space.windowIDs.first
        // The window focused now is about to be hidden: that is not focus moving to a hidden
        // window, so the reconcile must not switch back to it.
        lastSeenFocus = system.focusedWindowID()
        var result = reconcile()
        result.switchedTo = name
        if let target, !dryRun {
            try? system.focus(target)
        }
        return result
    }

    /// Send a window to another workspace, where it is parked; focus moves to its neighbour.
    @discardableResult
    public func move(_ window: WindowID, toWorkspace name: String) -> ReconcileResult {
        guard !isPaused, let target = workspace(named: name), let source = workspaceOf(window),
            source !== target
        else { return ReconcileResult() }
        let order = source.windowIDs
        let index = order.firstIndex(of: window) ?? 0
        let neighbour =
            order.filter { $0 != window }.dropFirst(max(0, index - 1)).first
            ?? order.first { $0 != window }
        if source.floating.contains(window) {
            source.removeFloating(window)
            target.addFloating(window)
            let result = reconcile()
            if source === workspace, let neighbour = lastFocused ?? neighbour, !dryRun {
                lastSeenFocus = neighbour
                try? system.focus(neighbour)
            }
            return result
        }
        source.remove(window)
        target.insert(
            window,
            after: focusMemory[name].flatMap { target.contains($0) ? $0 : nil } ?? target.windowIDs.last)
        focusMemory[name] = window
        if focusMemory[source.name] == window { focusMemory[source.name] = neighbour }
        let result = reconcile()
        if source === workspace, let neighbour, !dryRun {
            lastSeenFocus = neighbour
            try? system.focus(neighbour)
        }
        return result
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

    private func isSettled(_ frame: Rect, target: Rect, id: WindowID) -> Bool {
        if frame.isClose(to: target) { return true }
        if let accepted = accepted[id], accepted.target.isClose(to: target),
            frame.isClose(to: accepted.actual)
        {
            return true
        }
        return false
    }
}
