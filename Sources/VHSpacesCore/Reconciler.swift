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

extension ReconcileUrgency {
    /// How long a `.settle` reconcile waits for more moves and resizes; each one starts the wait
    /// again. While a mouse button is down the user drags or resizes a window: the app checks
    /// again at this interval and reconciles only once they let go. Short otherwise: an app
    /// moving its own window (a new window often moves a few times as it opens) gets its tile
    /// right away, while the moves of one burst still end in a single reconcile.
    public static func settleDelay(mouseButtonDown: Bool) -> Duration {
        mouseButtonDown ? .milliseconds(300) : .milliseconds(40)
    }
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

/// A display and the workspace it shows.
/// Which display a pinned workspace goes to (`workspace-to-monitor-force-assignment`).
public enum DisplayPattern: Hashable, Sendable {
    /// The main display.
    case main
    /// The first other display, left to right.
    case secondary
    /// Displays numbered left to right, from 1.
    case number(Int)
    /// A display whose name contains a match of this regular expression, case ignored.
    case name(String)
}

public struct Display: Hashable, Sendable, Codable {
    /// The display's visible frame: without the menu bar and the Dock.
    public var frame: Rect
    public var workspace: String

    public init(frame: Rect, workspace: String) {
        self.frame = frame
        self.workspace = workspace
    }
}

/// What the menu bar shows for one display: its workspace, and whether it is the current one.
public struct DisplayStatus: Hashable, Sendable {
    public var frame: Rect
    public var workspace: String
    public var isCurrent: Bool

    public init(frame: Rect, workspace: String, isCurrent: Bool) {
        self.frame = frame
        self.workspace = workspace
        self.isCurrent = isCurrent
    }
}

@MainActor
public final class Reconciler {
    public let system: any WindowSystem
    /// Every workspace, each with its own tree: the `fixed` ones in their order, then the others
    /// in the order they were created. Each display shows one; the windows of the others are
    /// parked (see `Parking`). A workspace not in `fixed` exists while it has windows or is shown.
    public private(set) var workspaces: [Workspace]
    /// The workspaces that always exist, even when empty: config `workspaces`, 1 to 9 by default.
    public private(set) var fixed: [String] = Command.defaultWorkspaces.map(\.raw)
    /// The current workspace: the one on the display with focus. Commands act on it.
    public private(set) var workspace: Workspace {
        didSet {
            if oldValue !== workspace {
                previousWorkspace = oldValue.name
                queueHook(.workspaceChanged(from: oldValue.name, to: workspace.name))
            }
            statusMayHaveChanged()
        }
    }
    /// Every display and the workspace on it, main display first, as of the last reconcile.
    public private(set) var displays: [Display] = [] {
        didSet {
            for display in displays { lastShownOn[display.workspace] = display.frame }
            statusMayHaveChanged()
        }
    }
    /// Workspaces pinned to a display: the first pattern that names a connected display wins.
    /// A pinned workspace shows only there while that display is connected.
    public var pins: [String: [DisplayPattern]] = [:]
    /// The names of the displays, in the order of `displays`.
    public private(set) var displayNames: [String] = []

    /// The display index `name` is pinned to among `frames` (the displays by default), nil when it
    /// is not pinned or none of its displays is connected.
    func pinnedDisplay(_ name: String, frames: [Rect]? = nil) -> Int? {
        guard let patterns = pins.first(where: { Self.sameName($0.key, name) })?.value else { return nil }
        let frames = frames ?? displays.map(\.frame)
        for pattern in patterns {
            if let index = frames.indices.first(where: { display($0, matches: pattern, frames: frames) }) {
                return index
            }
        }
        return nil
    }

    /// Whether display `index` of `frames` (main first) is the one `pattern` names.
    func display(_ index: Int, matches pattern: DisplayPattern, frames: [Rect]) -> Bool {
        let leftToRight = frames.indices.sorted {
            (frames[$0].minX, frames[$0].minY) < (frames[$1].minX, frames[$1].minY)
        }
        switch pattern {
        case .main: return index == 0
        case .secondary: return leftToRight.first { $0 != 0 } == index
        case .number(let number):
            return leftToRight.indices.contains(number - 1) && leftToRight[number - 1] == index
        case .name(let regex):
            return displayNames.indices.contains(index)
                && WindowRule.contains(displayNames[index], pattern: regex)
        }
    }

    /// Gaps that differ on some displays (`outer.top = [{ monitor.main = 16 }, 24]`).
    public var gapOverrides: [GapOverride] = []

    /// The gaps on display `index`: `gaps`, with the first matching override of each side.
    public func gaps(onDisplay index: Int) -> Gaps {
        let frames = displays.map(\.frame)
        var result = gaps
        for side in GapSide.allCases {
            if let match = gapOverrides.first(where: {
                $0.side == side && display(index, matches: $0.display, frames: frames)
            }) {
                result = result.setting(side, to: match.value)
            }
        }
        return result
    }

    /// The display each workspace was last shown on, so a hidden workspace comes back there
    /// instead of on the display with focus.
    private var lastShownOn: [String: Rect] = [:]

    /// A minimized window or one of a hidden app, out of the layout until it is back: where it
    /// was.
    private struct SetAside {
        var workspace: String
        /// The windows before it, nearest first, and after it: it goes back after the nearest one
        /// still there, or else before the nearest following one.
        var after: [WindowID]
        var before: [WindowID]
        var floating: Bool
        /// When it was set aside, so windows come back in their order.
        var order: Int
    }
    private var setAside: [WindowID: SetAside] = [:]
    private var setAsideCount = 0
    /// The display other than the main one each workspace was last shown on, so a display that
    /// comes back gets its workspace back.
    private var homes: [String: Rect] = [:]
    public var gaps: Gaps
    /// How a workspace lays out its first window: an accordion or tiles, and side by side,
    /// stacked, or nil for side by side on a wide display and stacked on a tall one.
    public var newWorkspaceAccordion = false
    public var newWorkspaceOrientation: Orientation?
    /// How far each window of an accordion is shifted, in points (`accordion-padding`).
    public var accordionPadding = Workspace.accordionStep
    /// Whether the mouse pointer goes to the middle of the display that gets focus by a command or
    /// key, unless it is on that display already (`on-focused-monitor-changed`).
    public var mouseFollowsFocus = false
    /// Which windows VHSpaces manages. The allowlist and per-app rules plug in here.
    public var shouldManage: (WindowInfo) -> Bool
    /// The config rule for a new window: float it, or open it on another workspace.
    /// Called with the window and the workspace it opens on (or is on, for `run-callback`).
    public var rule: (WindowInfo, String) -> WindowRule? = { _, _ in nil }
    /// Compute everything but never write frames.
    public var dryRun = false
    /// `automatically-unhide-macos-hidden-apps`: show an app hidden with cmd-h again at once,
    /// so its windows keep their places in the layout.
    public var unhidesHiddenApps = false {
        didSet { if unhidesHiddenApps, !oldValue { unhideIfManaged(system.hiddenApps()) } }
    }

    /// Show the apps again that have a window VHSpaces manages, if `unhidesHiddenApps`.
    func unhideIfManaged(_ apps: Set<ProcessID>) {
        guard unhidesHiddenApps, !isPaused, !dryRun, !apps.isEmpty else { return }
        let managed = Set(
            system.windows().filter { apps.contains($0.app.pid) && shouldManage($0) }.map(\.app.pid))
        for app in managed.sorted() { system.unhide(app) }
    }
    /// Asked to run `reconcile()` soon. The app coalesces requests into one reconcile per run
    /// loop turn (`.now`) or after a short pause (`.settle`). Unset in tests, which call
    /// `reconcileIfNeeded()` themselves.
    public var requestReconcile: ((ReconcileUrgency) -> Void)?
    /// Called after each reconcile that changed something.
    public var onReconcile: ((ReconcileResult) -> Void)?
    /// Called with the new `status` whenever it changes: a command, focus moving to another
    /// display or a hidden workspace, a display coming or going.
    public var onStatusChange: (([DisplayStatus]) -> Void)?
    private var lastStatus: [DisplayStatus] = []

    /// Every display's workspace, left to right (then top to bottom), the current one marked.
    /// Before the first reconcile, just the current workspace.
    public var status: [DisplayStatus] {
        guard !displays.isEmpty else {
            return [DisplayStatus(frame: .zero, workspace: workspace.name, isCurrent: true)]
        }
        return
            displays
            .sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
            .map {
                DisplayStatus(
                    frame: $0.frame, workspace: $0.workspace, isCurrent: $0.workspace == workspace.name)
            }
    }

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

    /// Skips the moment within a switch when the current workspace is set but its display not yet.
    private func statusMayHaveChanged() {
        let now = status
        guard now != lastStatus, now.contains(where: \.isCurrent) else { return }
        lastStatus = now
        onStatusChange?(now)
    }

    public private(set) var reconcileCount = 0
    /// While paused (VHSpaces disabled, or no Accessibility permission) events are ignored and
    /// nothing is written. `resume()` reconciles everything that changed in the meantime.
    public private(set) var isPaused = false
    public private(set) var needsReconcile = false
    /// When the first event since the last reconcile arrived.
    private var pendingSince: ContinuousClock.Instant?
    /// Whether an event other than a move or resize is pending.
    private var pendingUrgent = false
    private let clock = ContinuousClock()

    /// Windows in the tree as last seen, so their app is known while it does not answer.
    private var known: [WindowID: WindowInfo] = [:]
    /// The smallest size each tiled window's app accepts, learned when it refused a smaller frame.
    /// The layout gives it at least that, and the other windows share the rest.
    public private(set) var minimumSizes: [WindowID: Size] = [:]
    /// Windows whose size comes in steps, like a terminal's character cells: asked for the largest
    /// size on their grid that fits, so they need one write, not two.
    private var sizeGrids: [WindowID: SizeGrid] = [:]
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
    /// Where floating windows and dialogs go when their workspace moves to another display.
    private var relocations: [WindowID: (from: Rect, to: Rect)] = [:]
    /// The focused window as of the last reconcile, to notice when focus moves to a window on a
    /// hidden workspace (the user clicked it in the Dock or switched to its app).
    private var lastSeenFocus: WindowID? {
        didSet {
            if let window = lastSeenFocus, window != oldValue {
                if let oldValue { previousFocus = oldValue }
                queueHook(.focusChanged(window))
            }
        }
    }
    /// The window that had focus before the one that has it now, for `focus-back-and-forth`.
    public private(set) var previousFocus: WindowID?

    /// The workspace before or after the current one in the menu's list, going round with
    /// `wrapAround`; nil at the end of the list.
    public func workspaceName(after next: Bool, wrapAround: Bool) -> String? {
        let names = workspaceList.map(\.name)
        guard let here = names.firstIndex(of: workspace.name), names.count > 1 else { return nil }
        let index = here + (next ? 1 : -1)
        if names.indices.contains(index) { return names[index] }
        return wrapAround ? names[(index + names.count) % names.count] : nil
    }

    // MARK: - Hooks

    /// Something the config's hooks react to: `exec-on-workspace-change`, `on-focus-changed`.
    public enum HookEvent: Hashable, Sendable {
        case workspaceChanged(from: String, to: String)
        case focusChanged(WindowID)
    }

    /// Whether to collect hook events; off unless the config has hooks.
    public var queuesHooks = false
    /// Called when the first event since the last `takeHookEvents()` arrives. The app runs the
    /// hooks on the next run loop turn, never in the middle of a reconcile or a command.
    public var onHookEvent: (() -> Void)?
    private var hookEvents: [HookEvent] = []

    private func queueHook(_ event: HookEvent) {
        guard queuesHooks else { return }
        hookEvents.append(event)
        if hookEvents.count == 1 { onHookEvent?() }
    }

    /// The hook events since the last call, oldest first.
    public func takeHookEvents() -> [HookEvent] {
        defer { hookEvents = [] }
        return hookEvents
    }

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
        let names = Command.defaultWorkspaces.map(\.raw)
        workspaces = names.map { Self.sameName($0, workspace.name) ? workspace : Workspace(name: $0) }
        if !names.contains(where: { Self.sameName($0, workspace.name) }) {
            workspaces.append(workspace)
        }
        self.gaps = gaps
        self.shouldManage = shouldManage
    }

    /// Subscribe to window system events and tile what is there now.
    public func start() {
        system.onEvent = { [weak self] event in self?.handle(event) }
        needsReconcile = true
        reconcile()
        unhideIfManaged(system.hiddenApps())
    }

    public func pause() {
        isPaused = true
        needsReconcile = false
        pendingSince = nil
        pendingUrgent = false
    }

    @discardableResult
    public func resume() -> ReconcileResult {
        isPaused = false
        needsReconcile = true
        return reconcile()
    }

    public func handle(_ event: WindowSystemEvent) {
        guard !isPaused else { return }
        if case .appHidden(let app) = event {
            unhideIfManaged([app])
        }
        // Latency counts from the first event, but while only moves and resizes are pending from
        // the latest one: the moment the user let go of a window, or an app stopped moving it.
        let urgency = Self.urgency(of: event)
        if !needsReconcile || pendingSince == nil || !pendingUrgent {
            pendingSince = clock.now
        }
        pendingUrgent = pendingUrgent || urgency == .now
        needsReconcile = true
        requestReconcile?(urgency)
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
        pendingUrgent = false
        reconcileCount += 1
        var result = ReconcileResult()

        let all = system.windows()
        result.listing = start.duration(to: clock.now)
        let hung = system.unresponsiveApps
        // Windows of an app hidden with cmd-h give their space back until it is shown again.
        let hiddenApps = system.hiddenApps()
        let managed = all.filter { $0.isTileable && shouldManage($0) && !hiddenApps.contains($0.app.pid) }
        let current = Dictionary(managed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let focused = system.focusedWindowID()
        let screens = system.visibleFrames()
        let existing = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Drop windows that are gone, unless their app is just not answering right now. Minimized
        // windows and those of a hidden app are set aside, to come back to their place.
        let isHidden = { (id: WindowID) in
            existing[id].map { $0.isMinimized || hiddenApps.contains($0.app.pid) } ?? false
        }
        for space in workspaces {
            let order = space.windowIDs
            for id in order where current[id] == nil {
                if let app = known[id]?.app.pid, hung.contains(app) { continue }
                if isHidden(id), let index = order.firstIndex(of: id) {
                    setAside[id] = SetAside(
                        workspace: space.name, after: order[..<index].reversed(),
                        before: Array(order[(index + 1)...]),
                        floating: false, order: setAsideCount)
                    setAsideCount += 1
                }
                space.remove(id)
                known[id] = nil
                minimumSizes[id] = nil
                sizeGrids[id] = nil
                fullscreen[id] = nil
                accepted[id] = nil
                result.removed.append(id)
                if !isHidden(id) { rescueIfParked(existing[id], screens: screens, into: &result) }
            }
            for id in space.floating where current[id] == nil {
                if let app = known[id]?.app.pid, hung.contains(app) { continue }
                if isHidden(id) {
                    setAside[id] = SetAside(
                        workspace: space.name, after: [], before: [], floating: true, order: setAsideCount)
                    setAsideCount += 1
                }
                space.removeFloating(id)
                known[id] = nil
                minimumSizes[id] = nil
                sizeGrids[id] = nil
                fullscreen[id] = nil
                if !isHidden(id) { floatingFrames[id] = nil }
                result.removed.append(id)
                if !isHidden(id) { rescueIfParked(existing[id], screens: screens, into: &result) }
            }
        }
        // Set-aside windows that closed meanwhile are forgotten; the others whose app is shown
        // again go back to their workspace and place, before focus is followed.
        for id in setAside.keys where existing[id] == nil {
            setAside[id] = nil
            floatingFrames[id] = nil
        }
        let returning = setAside.filter { current[$0.key] != nil }.sorted { $0.value.order < $1.value.order }
        for (id, aside) in returning {
            setAside[id] = nil
            // Its workspace keeps the layout it had, even if these windows were all it held; only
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
            if id == focused { lastSeenFocus = nil }
        }

        // Dialogs and panels that closed, were minimized or are no longer managed.
        for id in attached.keys where existing[id].map(isAttachable) != true {
            attached[id] = nil
            floatingFrames[id] = nil
            rescueIfParked(existing[id], screens: screens, into: &result)
        }

        displayNames = system.displayNames()
        syncDisplays(screens)

        // Focus moved to a window on another display: its workspace becomes the current one.
        // Focus moved to a window on a hidden workspace: show that workspace, like i3.
        if let focused, focused != lastSeenFocus, !workspace.holds(focused),
            let space = workspaceOf(focused) ?? attached[focused].flatMap({ workspace(named: $0) })
        {
            // Current first, then shown: the menu bar gets one status change, not two.
            let hidden = !isShown(space)
            workspace = space
            if hidden { place(space) }
            result.switchedTo = space.name
        }
        lastSeenFocus = focused

        // Add new windows to the workspace of the display they opened on (the current one when
        // that is unclear), next to its last focused window, in a stable order.
        var anchors: [String: WindowID] = [:]
        // A config rule can float the window or put it on another workspace (hidden, like i3).
        for window in managed.sorted(by: { $0.id < $1.id }) where workspaceOf(window.id) == nil {
            let opensOn = shownWorkspace(at: window.frame, screens: screens) ?? workspace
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
            let space =
                spaces.contains { $0 === workspace } ? workspace : spaces.first(where: isShown) ?? first
            attached[window.id] = space.name
            if !Parking.isParked(window.frame, on: screens) {
                floatingFrames[window.id] = window.frame
            }
        }
        if let focused, workspace.contains(focused) {
            focusMemory[workspace.name] = focused
        }

        // Write only frames that differ from where the window is: first lay out the workspaces on
        // screen, then park the others, so the screen is never left empty in between.
        // Floating windows on screen are never moved, only remembered; coming back from a hidden
        // workspace, they return to where they were.
        var targets = layoutFrames()
        var onScreen: [WindowID] = []
        for display in displays {
            guard let space = workspace(named: display.workspace) else { continue }
            let attachedHere = attached.filter { $0.value == space.name }.keys.sorted()
            for id in space.floating + attachedHere {
                guard let window = current[id] ?? existing[id] else { continue }
                if let (from, to) = relocations.removeValue(forKey: id),
                    !Parking.isParked(window.frame, on: screens)
                {
                    let frame = window.frame
                    var moved = frame
                    moved.origin = Point(
                        x: frame.minX - from.minX + to.minX, y: frame.minY - from.minY + to.minY)
                    targets[id] = WindowRescue.frame(moved, movedInto: to)
                } else if Parking.isParked(window.frame, on: screens) {
                    targets[id] =
                        floatingFrames[id] ?? WindowRescue.frame(window.frame, movedInto: display.frame)
                } else {
                    floatingFrames[id] = window.frame
                }
            }
            onScreen += space.windowIDs + space.floating + attachedHere
        }
        let shownNames = Set(displays.map(\.workspace))
        let attachedHidden = attached.filter { !shownNames.contains($0.value) }.keys.sorted()
        let hidden =
            workspaces.filter { !shownNames.contains($0.name) }.flatMap { $0.windowIDs + $0.floating }
            + attachedHidden
        for id in hidden {
            guard let window = current[id] ?? existing[id] else { continue }
            targets[id] = Parking.frame(for: window.frame.size, on: screens)
        }
        var learned = false
        for id in onScreen + hidden {
            guard let target = targets[id], let window = current[id] ?? existing[id] else { continue }
            if isSettled(window.frame, target: target, id: id) { continue }
            result.writes[id] = target
            if dryRun { continue }
            do {
                let tiled = onScreen.contains(id) && workspaceOf(id)?.contains(id) == true
                var request = target
                if tiled, let grid = sizeGrids[id] { request.size = grid.fitting(target.size) }
                var actual = try system.setFrame(request, of: id)
                if tiled, let smaller = Self.probe(for: target, after: actual) {
                    // Bigger than asked: a minimum size, or a size that comes in steps, like a
                    // terminal's character cells. Asking for less tells them apart: a stepped
                    // window takes the step below and fits; a minimum stays where it is.
                    let second = try system.setFrame(smaller, of: id)
                    if second.width <= target.width + 1 && second.height <= target.height + 1 {
                        sizeGrids[id] = SizeGrid(
                            bigger: actual.size, smaller: second.size, old: sizeGrids[id])
                        actual = second
                    }
                }
                if onScreen.contains(id), learnMinimum(of: id, target: target, actual: actual) {
                    learned = true
                }
                if !actual.isClose(to: target) {
                    accepted[id] = (target, actual)  // minimum size or similar: accept it
                } else {
                    accepted[id] = nil
                }
            } catch {
                result.failures[id] = error
            }
        }

        // A window turned out bigger than its place: lay out again, so the others make room.
        if learned {
            needsReconcile = true
            requestReconcile?(.now)
        }
        // Not in a `defer`: a defer runs after the return value is copied, so its changes to
        // `result` would never reach the caller.
        removeUnusedWorkspaces()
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
        workspaces.first { Self.sameName($0.name, name) }
    }

    /// A new empty workspace named by the smallest number no workspace has and `taken` does not
    /// hold, for a display when every workspace is already on one.
    private func newWorkspace(avoiding taken: [String?]) -> Workspace {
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
        }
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
            prepare(space)
            space.insert(window, after: anchor ?? space.windowIDs.last)
            focusMemory[space.name] = window
        }
        return reconcile()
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
        let target = lastFocused ?? space.windowIDs.first
        // The window focused now is about to be hidden: that is not focus moving to a hidden
        // window, so the reconcile must not switch back to it.
        lastSeenFocus = system.focusedWindowID()
        var result = reconcile()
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
            let result = reconcile()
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
            var result = reconcile()
            result.switchedTo = target.name
            if !dryRun { try? system.focus(window) }
            return result
        }
        let result = reconcile()
        if source === workspace, let neighbour, !dryRun {
            lastSeenFocus = neighbour
            try? system.focus(neighbour)
        }
        return result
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

    // MARK: - Workspaces and displays

    /// The display `target` names, seen from the display with focus: by direction, or the next or
    /// previous one left to right, going round with `wrapAround`. Nil with one display or nothing
    /// there.
    public func displayIndex(_ target: DisplayTarget, wrapAround: Bool = false) -> Int? {
        guard displays.count > 1, let here = displays.firstIndex(where: { $0.workspace == workspace.name })
        else { return nil }
        switch target {
        case .direction(let direction):
            let frames = Dictionary(uniqueKeysWithValues: displays.indices.map { ($0, displays[$0].frame) })
            return Navigation.neighbour(of: here, direction, in: frames)
        case .next, .prev:
            let order = displays.indices.sorted {
                (displays[$0].frame.minX, displays[$0].frame.minY)
                    < (displays[$1].frame.minX, displays[$1].frame.minY)
            }
            guard let position = order.firstIndex(of: here) else { return nil }
            let next = position + (target == .next ? 1 : -1)
            if order.indices.contains(next) { return order[next] }
            return wrapAround ? order[(next + order.count) % order.count] : nil
        }
    }

    /// Move the current workspace to display `index`; it stays the current one. The workspace
    /// that display showed is hidden, and the display left behind shows the first empty
    /// workspace (the hidden one if every other workspace has windows).
    @discardableResult
    public func moveWorkspace(toDisplay index: Int) -> ReconcileResult {
        // A pinned workspace stays on its display.
        guard !isPaused, displays.indices.contains(index), pinnedDisplay(workspace.name) == nil,
            let here = displays.firstIndex(where: { $0.workspace == workspace.name }), here != index
        else { return ReconcileResult() }
        let replaced = displays[index].workspace
        var next = displays
        next[index].workspace = workspace.name
        next[here].workspace = filler(for: next, otherwise: replaced)
        relocate(workspace, from: displays[here].frame, to: displays[index].frame)
        displays = next
        return switchTo(workspace, keepFocus: true)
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

    /// The workspace that was current before this one, for `workspace-back-and-forth`.
    public private(set) var previousWorkspace: String?

    /// Switch to the workspace that was current before this one, like `show`: focus its display if
    /// it is shown, else show it here. One that went away in the meantime comes back empty.
    @discardableResult
    public func backAndForth() -> ReconcileResult {
        guard let previous = previousWorkspace else { return ReconcileResult() }
        return show(previous)
    }

    /// Make the workspace on display `index` the current one, also when it has no windows.
    @discardableResult
    public func focusMonitor(_ index: Int) -> ReconcileResult {
        guard !isPaused, displays.indices.contains(index) else { return ReconcileResult() }
        return show(displays[index].workspace)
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

    /// The frame to ask a window for when it came back bigger than `target`: smaller by as much as
    /// it overshot, along each axis that did. Nil when it fits.
    static func probe(for target: Rect, after actual: Rect) -> Rect? {
        let wider = actual.width - target.width
        let taller = actual.height - target.height
        guard wider > 1 || taller > 1 else { return nil }
        var smaller = target
        if wider > 1 { smaller.size.width = max(1, target.width - wider) }
        if taller > 1 { smaller.size.height = max(1, target.height - taller) }
        return smaller
    }

    /// A tiled window that stayed wider or taller than `target` cannot get smaller than that.
    /// Returns whether its known minimum grew.
    private func learnMinimum(of id: WindowID, target: Rect, actual: Rect) -> Bool {
        guard workspaceOf(id)?.contains(id) == true else { return false }
        let old = minimumSizes[id] ?? Size(width: 0, height: 0)
        var new = old
        if actual.width > target.width + 1 { new.width = max(old.width, actual.width) }
        if actual.height > target.height + 1 { new.height = max(old.height, actual.height) }
        guard new != old else { return false }
        minimumSizes[id] = new
        return true
    }

    /// The display of the current workspace.
    public var currentDisplay: Rect? { display(of: workspace)?.frame }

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

    /// An empty workspace about to get its first tiled window starts with the configured layout.
    private func prepare(_ space: Workspace) {
        guard space.isEmpty else { return }
        let frame = display(of: space)?.frame ?? displays.first?.frame
        let wide = frame.map { $0.width >= $0.height } ?? true
        space.startEmpty(
            orientation: newWorkspaceOrientation ?? (wide ? .horizontal : .vertical),
            accordion: newWorkspaceAccordion)
    }

    /// The workspace for a display that gave its own away: the first one with no windows that
    /// `displays` does not show, else `fallback`.
    private func filler(for displays: [Display], otherwise fallback: String) -> String {
        let shown = Set(displays.map(\.workspace))
        return workspaces.first {
            !shown.contains($0.name) && $0.hasNoWindows && pinnedDisplay($0.name) == nil
        }?.name ?? fallback
    }

    /// Floating windows and dialogs stay where they are on screen: when their workspace moves to
    /// another display, take them along, at the same place relative to the display.
    private func relocate(_ space: Workspace, from: Rect, to: Rect) {
        for id in space.floating + attached.filter({ $0.value == space.name }).keys.sorted() {
            relocations[id] = (from, to)
        }
    }

    /// Make `space` the current workspace after the displays changed and reconcile. Focus goes
    /// to the window last focused there, unless `keepFocus` (it moved with its workspace).
    private func switchTo(_ space: Workspace, keepFocus: Bool) -> ReconcileResult {
        workspace = space
        let target = keepFocus ? nil : lastFocused ?? space.windowIDs.first
        lastSeenFocus = system.focusedWindowID()
        var result = reconcile()
        result.switchedTo = space.name
        if let target, !dryRun {
            try? system.focus(target)
        }
        return result
    }

    // MARK: - Displays

    public func isShown(_ space: Workspace) -> Bool {
        displays.contains { $0.workspace == space.name }
    }

    /// The display a shown workspace is on.
    public func display(of space: Workspace) -> Display? {
        displays.first { $0.workspace == space.name }
    }

    /// The layout frames of every tiled window on screen.
    public func layoutFrames() -> [WindowID: Rect] {
        var frames: [WindowID: Rect] = [:]
        for (index, display) in displays.enumerated() {
            guard let space = workspace(named: display.workspace) else { continue }
            let gaps = gaps(onDisplay: index)
            var layout = space.layout(
                in: display.frame, gaps: gaps, accordionPadding: accordionPadding, minimums: minimumSizes)
            // A fullscreen window covers the display; the others keep their places behind it.
            for (id, noOuterGaps) in fullscreen where layout[id] != nil {
                layout[id] = noOuterGaps ? display.frame : gaps.content(of: display.frame).rounded
            }
            frames.merge(layout) { first, _ in first }
        }
        return frames
    }

    /// Tiled windows made fullscreen with `fullscreen`, each with whether it covers the outer gaps
    /// too. At most one per workspace.
    public private(set) var fullscreen: [WindowID: Bool] = [:]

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
        reconcile()
        if on, !dryRun { try? system.focus(window) }  // on top of the others
        return on
    }

    /// Put the hidden `space` on the display it was last shown on, or on the main display if it
    /// was never shown or that display is gone.
    private func place(_ space: Workspace) {
        guard !displays.isEmpty else { return }
        displays[homeDisplay(of: space.name)].workspace = space.name
    }

    /// The display a workspace is on, or comes back on when it is shown without a display named:
    /// its pinned display, then the one it was last shown on, then the main display.
    public func homeDisplay(of name: String) -> Int {
        if let shown = displays.firstIndex(where: { $0.workspace == name }) { return shown }
        let home = lastShownOn[name].flatMap { frame in
            displays.firstIndex { $0.frame.isClose(to: frame) }
        }
        return pinnedDisplay(name) ?? home ?? 0
    }

    /// The displays' numbers as config patterns count them: left to right, from 1.
    public var displayNumbers: [Int] {
        let frames = displays.map(\.frame)
        let leftToRight = frames.indices.sorted {
            (frames[$0].minX, frames[$0].minY) < (frames[$1].minX, frames[$1].minY)
        }
        var numbers = Array(repeating: 0, count: frames.count)
        for (position, index) in leftToRight.enumerated() { numbers[index] = position + 1 }
        return numbers
    }

    /// The shown workspace of the display holding most of `frame`; nil when it is on none.
    private func shownWorkspace(at frame: Rect, screens: [Rect]) -> Workspace? {
        guard displays.count > 1 else { return nil }
        let best = displays.max { a, b in
            (a.frame.intersection(frame)?.area ?? 0) < (b.frame.intersection(frame)?.area ?? 0)
        }
        guard let best, best.frame.intersects(frame) else { return nil }
        return workspace(named: best.workspace)
    }

    /// Match the displays to `screens` (main first): a display whose frame did not change keeps
    /// its workspace; with as many displays as before, the rest keep theirs in order (the Dock or
    /// the resolution changed). A display that comes back gets the workspace it last showed;
    /// another new display gets the first workspace with no windows that is not shown. The
    /// workspace of a display that went away is hidden: its windows are parked.
    func syncDisplays(_ screens: [Rect]) {
        guard !screens.isEmpty else { return }
        var assigned: [String?] = Array(repeating: nil, count: screens.count)
        var unmatched = displays
        for (index, screen) in screens.enumerated() {
            if let match = unmatched.firstIndex(where: { $0.frame.isClose(to: screen) }) {
                assigned[index] = unmatched.remove(at: match).workspace
            }
        }
        if screens.count == displays.count {
            for index in screens.indices where assigned[index] == nil {
                let name = displays[index].workspace
                if !assigned.contains(name) { assigned[index] = name }
            }
        }
        for index in screens.indices where assigned[index] == nil {
            let free = workspaces.filter { !assigned.contains($0.name) }
            let unpinned = free.filter { pinnedDisplay($0.name, frames: screens) == nil }
            let pinnedHere = free.first { pinnedDisplay($0.name, frames: screens) == index }
            let returning = unpinned.first { homes[$0.name]?.isClose(to: screens[index]) == true }
            let keepsCurrent =
                displays.isEmpty && index == 0 && !assigned.contains(workspace.name)
                && (pinnedDisplay(workspace.name, frames: screens) ?? 0) == 0
            let pick =
                (keepsCurrent ? workspace : nil) ?? pinnedHere
                ?? returning ?? unpinned.first { $0.hasNoWindows } ?? unpinned.first
            assigned[index] = (pick ?? newWorkspace(avoiding: assigned)).name
        }
        let before = displays
        displays = zip(screens, assigned).compactMap { screen, name in
            name.map { Display(frame: screen, workspace: $0) }
        }
        // A display whose frame changed (the Dock, the resolution) keeps the hidden workspaces
        // that were last shown on it.
        for old in before {
            guard let new = displays.first(where: { $0.workspace == old.workspace }),
                !new.frame.isClose(to: old.frame)
            else { continue }
            for (name, frame) in lastShownOn
            where frame.isClose(to: old.frame)
                && !displays.contains(where: { $0.workspace == name })
            {
                lastShownOn[name] = new.frame
            }
        }
        // The main display is always there; remember only the others, each with the workspace it
        // shows now, not the ones it showed before.
        for display in displays.dropFirst() {
            homes = homes.filter { !$0.value.isClose(to: display.frame) }
            homes[display.workspace] = display.frame
        }
        if !isShown(workspace), let main = displays.first.flatMap({ workspace(named: $0.workspace) }) {
            workspace = main
        }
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
