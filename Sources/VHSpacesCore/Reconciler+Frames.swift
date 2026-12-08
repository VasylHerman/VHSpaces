import Foundation

// Frames: the layout of the workspaces on screen, parking the others, and writing only what
// changed, learning minimum sizes and size steps on the way.
extension Reconciler {
    /// Writes only frames that differ from where the window is: first lays out the workspaces on
    /// screen, then parks the others, so the screen is never left empty in between. Floating
    /// windows on screen are never moved, only remembered; coming back from a hidden workspace,
    /// they return to where they were.
    func writeFrames(_ seen: inout ReconcileSnapshot, into result: inout ReconcileResult) {
        var targets = layoutFrames()
        var onScreen: [WindowID] = []
        for display in displays {
            guard let space = workspace(named: display.workspace) else { continue }
            let attachedHere = attached.filter { $0.value == space.name }.keys.sorted()
            for id in space.floating + attachedHere {
                guard let window = seen.current[id] ?? seen.existing[id] else { continue }
                if let (from, to) = relocations.removeValue(forKey: id),
                    !Parking.isParked(window.frame, on: seen.screens)
                {
                    let frame = window.frame
                    var moved = frame
                    moved.origin = Point(
                        x: frame.minX - from.minX + to.minX, y: frame.minY - from.minY + to.minY)
                    targets[id] = WindowRescue.frame(moved, movedInto: to)
                } else if Parking.isParked(window.frame, on: seen.screens) {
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
            guard let window = seen.current[id] ?? seen.existing[id] else { continue }
            targets[id] = Parking.frame(for: window.frame.size, on: seen.screens)
        }
        var learned = false
        for id in onScreen + hidden {
            guard let target = targets[id], let window = seen.current[id] ?? seen.existing[id] else {
                continue
            }
            if isSettled(window.frame, target: target, id: id) {
                snapBacks[id] = nil
                continue
            }
            // Asked for already, the answer not back yet: the frame seen is from before.
            if let flight = inFlight[id], flight.target.isClose(to: target),
                flight.since.duration(to: clock.now) < Self.answerTimeout
            {
                continue
            }
            if let back = snapBacks[id], back.target.isClose(to: target), window.frame.isClose(to: back.frame)
            {
                guard back.count < Self.snapBackLimit else {
                    // Bigger than its tile: the others make room, as for a minimum size. Else
                    // (smaller, or only moved) it is left where it is.
                    snapBacks[id] = nil
                    if onScreen.contains(id), learnMinimum(of: id, target: target, actual: window.frame) {
                        learned = true
                    } else {
                        accepted[id] = (target, window.frame)
                    }
                    continue
                }
                snapBacks[id]?.count += 1
            } else {
                snapBacks[id] = (target, window.frame, 1)
            }
            result.writes[id] = target
            if dryRun { continue }
            let tiled = onScreen.contains(id) && workspaceOf(id)?.contains(id) == true
            var request = target
            if tiled, let grid = sizeGrids[id] { request.size = grid.fitting(target.size) }
            inFlight[id] = InFlight(
                target: target, tiled: tiled, onScreen: onScreen.contains(id), since: clock.now)
            let writeStart = clock.now
            system.requestFrame(request, of: id, target: target, probe: tiled)
            // Taken as asked until the answer says otherwise: a command right after this one
            // lays out from these frames.
            seen.moved(id, to: request)
            result.writing += writeStart.duration(to: clock.now)
        }

        // A window turned out bigger than its place: lay out again, so the others make room.
        if learned {
            needsReconcile = true
            requestReconcile?(.now)
        }
    }

    /// How long a frame request may go unanswered before it is asked for again.
    static let answerTimeout: Duration = .seconds(1)

    /// The app's answer to a frame request: learns what the window cannot do. A window that came
    /// back bigger than asked has a minimum size, or a size that comes in steps, like a terminal's
    /// character cells; asking for less told them apart: a stepped window took the step below and
    /// fit, a minimum stayed where it was.
    func answered(_ answer: FrameAnswer) {
        let id = answer.window
        guard let flight = inFlight[id], flight.target.isClose(to: answer.target) else { return }
        inFlight[id] = nil
        guard var actual = answer.first else {
            if let error = answer.error { onWriteFailure?(id, error) }
            return
        }
        if flight.tiled, let second = answer.second,
            second.width <= flight.target.width + 1 && second.height <= flight.target.height + 1
        {
            sizeGrids[id] = SizeGrid(bigger: actual.size, smaller: second.size, old: sizeGrids[id])
            actual = second
        } else if let second = answer.second {
            actual = second
        }
        lastSeen?.moved(id, to: actual)
        let learned = flight.onScreen && learnMinimum(of: id, target: flight.target, actual: actual)
        accepted[id] = actual.isClose(to: flight.target) ? nil : (flight.target, actual)
        // A window turned out bigger than its place: lay out again, so the others make room.
        if learned {
            needsReconcile = true
            requestReconcile?(.now)
        }
    }

    /// The frame to ask a window for when it came back bigger than `target`: smaller by as much as
    /// it overshot, along each axis that did. Nil when it fits.
    nonisolated public static func probe(for target: Rect, after actual: Rect) -> Rect? {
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

    private func isSettled(_ frame: Rect, target: Rect, id: WindowID) -> Bool {
        if frame.isClose(to: target) { return true }
        if let accepted = accepted[id], accepted.target.isClose(to: target),
            frame.isClose(to: accepted.actual)
        {
            return true
        }
        return false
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
}
