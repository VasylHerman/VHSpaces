import Foundation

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

// Displays: which workspace each display shows, pins, gaps per display, the display status.
extension Reconciler {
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

    /// Skips the moment within a switch when the current workspace is set but its display not yet.
    func statusMayHaveChanged() {
        let now = status
        guard now != lastStatus, now.contains(where: \.isCurrent) else { return }
        lastStatus = now
        onStatusChange?(now)
    }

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

    /// Make the workspace on display `index` the current one, also when it has no windows.
    @discardableResult
    public func focusMonitor(_ index: Int) -> ReconcileResult {
        guard !isPaused, displays.indices.contains(index) else { return ReconcileResult() }
        return show(displays[index].workspace)
    }

    /// The display of the current workspace.
    public var currentDisplay: Rect? { display(of: workspace)?.frame }

    /// The workspace for a display that gave its own away: the first one with no windows that
    /// `displays` does not show, else `fallback`.
    func filler(for displays: [Display], otherwise fallback: String) -> String {
        let shown = Set(displays.map(\.workspace))
        return workspaces.first {
            !shown.contains($0.name) && $0.hasNoWindows && pinnedDisplay($0.name) == nil
        }?.name ?? fallback
    }

    /// Floating windows and dialogs stay where they are on screen: when their workspace moves to
    /// another display, take them along, at the same place relative to the display.
    func relocate(_ space: Workspace, from: Rect, to: Rect) {
        for id in space.floating + attached.filter({ $0.value == space.name }).keys.sorted() {
            relocations[id] = (from, to)
        }
    }

    public func isShown(_ space: Workspace) -> Bool {
        displays.contains { $0.workspace == space.name }
    }

    /// The display a shown workspace is on.
    public func display(of space: Workspace) -> Display? {
        displays.first { $0.workspace == space.name }
    }

    /// Put the hidden `space` on the display it was last shown on, or on the main display if it
    /// was never shown or that display is gone.
    func place(_ space: Workspace) {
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
    func shownWorkspace(at frame: Rect, screens: [Rect]) -> Workspace? {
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
}
