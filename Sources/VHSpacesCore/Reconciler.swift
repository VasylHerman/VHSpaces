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
    /// From the first event that asked for this reconcile to its end; nil if no event asked.
    public var latency: Duration?
    /// How long the reconcile itself took.
    public var duration: Duration = .zero

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && writes.isEmpty && failures.isEmpty }

    public static func == (lhs: ReconcileResult, rhs: ReconcileResult) -> Bool {
        lhs.added == rhs.added && lhs.removed == rhs.removed && lhs.writes == rhs.writes
            && lhs.failures == rhs.failures
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(added)
        hasher.combine(removed)
    }
}

@MainActor
public final class Reconciler {
    public let system: any WindowSystem
    public let workspace: Workspace
    public var gaps: Gaps
    /// Which windows VHSpaces manages. The allowlist and per-app rules plug in here.
    public var shouldManage: (WindowInfo) -> Bool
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
    /// The most recently focused window in the tree: new windows open next to it.
    public private(set) var lastFocused: WindowID?

    public init(
        system: any WindowSystem,
        workspace: Workspace,
        gaps: Gaps = .none,
        shouldManage: @escaping (WindowInfo) -> Bool = { _ in true }
    ) {
        self.system = system
        self.workspace = workspace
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
        let hung = system.unresponsiveApps
        let managed = all.filter { $0.isTileable && shouldManage($0) }
        let current = Dictionary(managed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let focused = system.focusedWindowID()

        // Drop windows that are gone, unless their app is just not answering right now.
        for id in workspace.windowIDs where current[id] == nil {
            if let app = known[id]?.app.pid, hung.contains(app) { continue }
            workspace.remove(id)
            known[id] = nil
            accepted[id] = nil
            result.removed.append(id)
        }

        // Add new windows next to the last focused one, in a stable order.
        var anchor = lastFocused.flatMap { workspace.contains($0) ? $0 : nil } ?? workspace.windowIDs.last
        for window in managed.sorted(by: { $0.id < $1.id }) where !workspace.contains(window.id) {
            workspace.insert(window.id, after: anchor)
            anchor = window.id
            result.added.append(window.id)
        }
        for window in managed {
            known[window.id] = window
        }
        if let focused, workspace.contains(focused) {
            lastFocused = focused
        }

        // Write only frames that differ from where the window is.
        let frames = workspace.layout(in: system.visibleFrame(), gaps: gaps)
        for id in workspace.windowIDs {
            guard let target = frames[id], let window = current[id] else { continue }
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
