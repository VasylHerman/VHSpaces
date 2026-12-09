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
    /// How much of it went to writing frames: each write waits for the app to take it.
    public var writing: Duration = .zero
    /// Laid out from the windows as last seen, without listing them: `Reconciler.layOut()`.
    public var quick = false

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
    /// Every workspace, each with its own tree: the `fixed` ones in their order, then the others
    /// in the order they were created. Each display shows one; the windows of the others are
    /// parked (see `Parking`). A workspace not in `fixed` exists while it has windows or is shown.
    public internal(set) var workspaces: [Workspace]
    /// The workspaces that always exist, even when empty: config `workspaces`, 1 to 9 by default.
    public internal(set) var fixed: [String] = Command.defaultWorkspaces.map(\.raw)
    /// The current workspace: the one on the display with focus. Commands act on it.
    public internal(set) var workspace: Workspace {
        didSet {
            if oldValue !== workspace {
                previousWorkspace = oldValue.name
                queueHook(.workspaceChanged(from: oldValue.name, to: workspace.name))
            }
            statusMayHaveChanged()
        }
    }
    /// Every display and the workspace on it, main display first, as of the last reconcile.
    public internal(set) var displays: [Display] = [] {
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

    /// Gaps that differ on some displays (`outer.top = [{ monitor.main = 16 }, 24]`).
    public var gapOverrides: [GapOverride] = []

    /// The display each workspace was last shown on, so a hidden workspace comes back there
    /// instead of on the display with focus.
    var lastShownOn: [String: Rect] = [:]

    /// A minimized window or one of a hidden app, out of the layout until it is back: where it
    /// was.
    struct SetAside {
        var workspace: String
        /// The windows before it, nearest first, and after it: it goes back after the nearest one
        /// still there, or else before the nearest following one.
        var after: [WindowID]
        var before: [WindowID]
        var floating: Bool
        /// In native fullscreen, on a Space of its own: showing its workspace focuses it.
        var fullscreen = false
        /// When it was set aside, so windows come back in their order.
        var order: Int
    }
    var setAside: [WindowID: SetAside] = [:]
    var setAsideCount = 0
    /// The display other than the main one each workspace was last shown on, so a display that
    /// comes back gets its workspace back.
    var homes: [String: Rect] = [:]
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

    /// Asked to run `reconcile()` soon. The app coalesces requests into one reconcile per run
    /// loop turn (`.now`) or after a short pause (`.settle`). Unset in tests, which call
    /// `reconcileIfNeeded()` themselves.
    public var requestReconcile: ((ReconcileUrgency) -> Void)?
    /// Called after each reconcile that changed something.
    public var onReconcile: ((ReconcileResult) -> Void)?
    /// Called with the new `status` whenever it changes: a command, focus moving to another
    /// display or a hidden workspace, a display coming or going.
    public var onStatusChange: (([DisplayStatus]) -> Void)?
    var lastStatus: [DisplayStatus] = []

    public private(set) var reconcileCount = 0
    /// While paused (VHSpaces disabled, or no Accessibility permission) events are ignored and
    /// nothing is written. `resume()` reconciles everything that changed in the meantime.
    public private(set) var isPaused = false
    public internal(set) var needsReconcile = false
    /// When the first event since the last reconcile arrived.
    var pendingSince: ContinuousClock.Instant?
    /// Whether an event other than a move or resize is pending.
    var pendingUrgent = false
    let clock = ContinuousClock()

    /// Windows in the tree as last seen, so their app is known while it does not answer.
    var known: [WindowID: WindowInfo] = [:]
    /// Every window as the last reconcile listed it, with the frames written since: commands lay
    /// out from it without asking every app for its windows first (see `layOut()`).
    var lastSeen: ReconcileSnapshot?
    /// The smallest size each tiled window's app accepts, learned when it refused a smaller frame.
    /// The layout gives it at least that, and the other windows share the rest.
    public internal(set) var minimumSizes: [WindowID: Size] = [:]
    /// Windows whose size comes in steps, like a terminal's character cells: asked for the largest
    /// size on their grid that fits, so they need one write, not two.
    var sizeGrids: [WindowID: SizeGrid] = [:]
    /// Frames an app insisted on: written `target`, app took `actual`. Not fought again.
    var accepted: [WindowID: (target: Rect, actual: Rect)] = [:]
    /// Windows found at the same `frame` again when `target` was about to be written again: the
    /// app took the write, then went back on its own (a terminal settling on its own number of
    /// rows). After a few times their frame is accepted, so VHSpaces does not fight them forever.
    var snapBacks: [WindowID: (target: Rect, frame: Rect, count: Int)] = [:]
    /// Frame requests not answered yet: the layout's frame, and how to learn from the answer.
    struct InFlight {
        var target: Rect
        var tiled: Bool
        var onScreen: Bool
        var since: ContinuousClock.Instant
    }
    var inFlight: [WindowID: InFlight] = [:]
    /// Called when the app refused a frame request, for the log.
    public var onWriteFailure: ((WindowID, WindowSystemError) -> Void)?
    /// How often a window may go back before its frame is accepted.
    static let snapBackLimit = 3
    /// The most recently focused window of each workspace, by name: new windows open next to
    /// it, and it gets focus when the workspace is shown again.
    var focusMemory: [String: WindowID] = [:]
    /// Dialogs and panels (never tiled) of apps with windows on a workspace, by the workspace
    /// they belong to: hidden and shown with it, like floating windows. Sheets move with their
    /// window by themselves.
    public internal(set) var attached: [WindowID: String] = [:]
    /// Where each floating or attached window was last seen on screen, to put it back there when its
    /// workspace is shown again.
    var floatingFrames: [WindowID: Rect] = [:]
    /// Where floating windows and dialogs go when their workspace moves to another display.
    var relocations: [WindowID: (from: Rect, to: Rect)] = [:]
    /// The focused window as of the last reconcile, to notice when focus moves to a window on a
    /// hidden workspace (the user clicked it in the Dock or switched to its app).
    var lastSeenFocus: WindowID? {
        didSet {
            if let window = lastSeenFocus, window != oldValue {
                if let oldValue { previousFocus = oldValue }
                queueHook(.focusChanged(window))
            }
        }
    }
    /// The window that had focus before the one that has it now, for `focus-back-and-forth`.
    public private(set) var previousFocus: WindowID?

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
        if case .frameSet(let answer) = event {
            answered(answer)  // the moves and resizes it caused come as their own events
            return
        }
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
        // Windows of an app hidden with cmd-h give their space back until it is shown again.
        let hiddenApps = system.hiddenApps()
        var seen = ReconcileSnapshot(
            all: all,
            managed: all.filter { $0.isTileable && shouldManage($0) && !hiddenApps.contains($0.app.pid) },
            hung: system.unresponsiveApps, hiddenApps: hiddenApps, focused: system.focusedWindowID(),
            screens: system.visibleFrames())
        seen.elsewhere = Dictionary(
            system.windowsElsewhere.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        dropGone(seen, into: &result)
        bringBack(seen, into: &result)
        adoptFullscreen(seen)
        dropClosedPanels(seen, into: &result)
        displayNames = system.displayNames()
        syncDisplays(seen.screens)
        followFocus(seen, into: &result)
        addNew(seen, into: &result)
        attachPanels(seen)
        if let focused = seen.focused,
            workspace.contains(focused)
                || setAside[focused].map({ $0.fullscreen && Self.sameName($0.workspace, workspace.name) })
                    == true
        {
            focusMemory[workspace.name] = focused
        }
        writeFrames(&seen, into: &result)
        lastSeen = seen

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

    /// After a command changed the tree: write the frames it asks for at once, from the windows as
    /// last seen, instead of first asking every app for its windows, which a busy app makes the
    /// key wait for. A full reconcile follows soon after, together with the moves these writes
    /// cause, and fixes whatever changed in the meantime: a window that closed, moved or opened.
    @discardableResult
    public func layOut() -> ReconcileResult {
        guard !isPaused else { return ReconcileResult() }
        guard var seen = lastSeen else { return reconcile() }
        let start = clock.now
        var result = ReconcileResult()
        result.quick = true
        writeFrames(&seen, into: &result)
        lastSeen = seen
        removeUnusedWorkspaces()
        result.duration = start.duration(to: clock.now)
        needsReconcile = true
        requestReconcile?(.settle)
        if !result.isEmpty {
            onReconcile?(result)
        }
        return result
    }

    /// A window as last seen, without asking the apps: nil if no reconcile has listed it.
    public func lastSeenWindow(_ id: WindowID) -> WindowInfo? {
        lastSeen?.existing[id] ?? known[id]
    }

    /// The workspace that was current before this one, for `workspace-back-and-forth`.
    public private(set) var previousWorkspace: String?

    /// Tiled windows made fullscreen with `fullscreen`, each with whether it covers the outer gaps
    /// too. At most one per workspace.
    public internal(set) var fullscreen: [WindowID: Bool] = [:]

}

/// What one reconcile sees of the windows, listed once.
struct ReconcileSnapshot {
    /// Every window, managed or not.
    let all: [WindowInfo]
    /// The windows VHSpaces tiles or floats: tileable, allowed and not of a hidden app.
    let managed: [WindowInfo]
    /// Apps that did not answer in time: their windows are kept, not dropped.
    let hung: Set<ProcessID>
    /// Windows on another macOS Space (native fullscreen): kept, not dropped.
    var elsewhere: [WindowID: WindowInfo] = [:]
    /// Apps hidden with cmd-h.
    let hiddenApps: Set<ProcessID>
    let focused: WindowID?
    let screens: [Rect]
    /// `managed` by ID.
    private(set) var current: [WindowID: WindowInfo]
    /// `all` by ID.
    private(set) var existing: [WindowID: WindowInfo]

    init(
        all: [WindowInfo], managed: [WindowInfo], hung: Set<ProcessID>, hiddenApps: Set<ProcessID>,
        focused: WindowID?, screens: [Rect]
    ) {
        self.all = all
        self.managed = managed
        self.hung = hung
        self.hiddenApps = hiddenApps
        self.focused = focused
        self.screens = screens
        current = Dictionary(managed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        existing = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A frame VHSpaces wrote, as the app took it.
    mutating func moved(_ id: WindowID, to frame: Rect) {
        current[id]?.frame = frame
        existing[id]?.frame = frame
    }

    /// Minimized, in native fullscreen, or of a hidden app: set aside rather than dropped.
    func isHidden(_ id: WindowID) -> Bool {
        info(id).map { $0.isMinimized || $0.isFullscreen || hiddenApps.contains($0.app.pid) } ?? false
    }

    /// The window as last read, on the Space shown or another one.
    func info(_ id: WindowID) -> WindowInfo? { existing[id] ?? elsewhere[id] }

    /// In native fullscreen on a Space not shown.
    func isFullscreenElsewhere(_ id: WindowID) -> Bool { elsewhere[id]?.isFullscreen == true }

    /// Not listed, but it still exists: on another Space, or its app did not answer.
    func isAway(_ id: WindowID, app: ProcessID?) -> Bool {
        elsewhere[id] != nil || app.map(hung.contains) == true
    }
}
