// Directional focus and move (`focus left`, `move right`, …).

extension Direction {
    /// The orientation of a container that lays windows out along this direction.
    public var axis: Orientation { self == .left || self == .right ? .horizontal : .vertical }

    /// Right and down go forward in a container's children.
    var isForward: Bool { self == .right || self == .down }
}

public enum Navigation {
    /// The window to focus from `window` in `direction`, by geometry: windows that overlap on the
    /// other axis come first, then the nearest one, then the one best lined up. Nil at the edge:
    /// focus does not wrap around.
    public static func neighbour<Key: Hashable & Comparable>(
        of window: Key, _ direction: Direction, in frames: [Key: Rect]
    ) -> Key? {
        guard let from = frames[window] else { return nil }
        let tolerance = 1.0
        func gap(_ to: Rect) -> Double {
            switch direction {
            case .left: from.minX - to.maxX
            case .right: to.minX - from.maxX
            case .up: from.minY - to.maxY
            case .down: to.minY - from.maxY
            }
        }
        func overlap(_ to: Rect) -> Double {
            direction.axis == .horizontal
                ? min(from.maxY, to.maxY) - max(from.minY, to.minY)
                : min(from.maxX, to.maxX) - max(from.minX, to.minX)
        }
        func offset(_ to: Rect) -> Double {
            direction.axis == .horizontal ? abs(from.midY - to.midY) : abs(from.midX - to.midX)
        }
        let candidates = frames.filter { $0.key != window && gap($0.value) >= -tolerance }
        return candidates.min { a, b in
            let key = { (rect: Rect) in (overlap(rect) > 0 ? 0 : 1, max(0, gap(rect)), offset(rect)) }
            let (ka, kb) = (key(a.value), key(b.value))
            return ka != kb ? ka < kb : a.key < b.key
        }?.key
    }

    /// The window focus wraps around to from `window` going `direction` past the last one: the
    /// one at the far side, coming back in from the opposite edge. Windows that overlap on the
    /// other axis come first, then the one nearest that edge, then the one best lined up.
    public static func wrapTarget<Key: Hashable & Comparable>(
        of window: Key, _ direction: Direction, in frames: [Key: Rect]
    ) -> Key? {
        guard let from = frames[window] else { return nil }
        let all = frames.values
        func depth(_ to: Rect) -> Double {
            switch direction {
            case .right: to.minX - (all.map(\.minX).min() ?? 0)
            case .left: (all.map(\.maxX).max() ?? 0) - to.maxX
            case .down: to.minY - (all.map(\.minY).min() ?? 0)
            case .up: (all.map(\.maxY).max() ?? 0) - to.maxY
            }
        }
        func overlap(_ to: Rect) -> Double {
            direction.axis == .horizontal
                ? min(from.maxY, to.maxY) - max(from.minY, to.minY)
                : min(from.maxX, to.maxX) - max(from.minX, to.minX)
        }
        func offset(_ to: Rect) -> Double {
            direction.axis == .horizontal ? abs(from.midY - to.midY) : abs(from.midX - to.midX)
        }
        return frames.filter { $0.key != window }.min { a, b in
            let key = { (rect: Rect) in (overlap(rect) > 0 ? 0 : 1, depth(rect).rounded(), offset(rect)) }
            let (ka, kb) = (key(a.value), key(b.value))
            return ka != kb ? ka < kb : a.key < b.key
        }?.key
    }
}

extension Workspace {
    /// The window to focus from `window` inside an accordion split along `direction`: the first
    /// window of the next child that way. Nil when the window is in no such accordion or at its
    /// end; then focus goes by geometry, since the windows of an accordion overlap.
    public func accordionNeighbour(of window: WindowID, _ direction: Direction) -> WindowID? {
        guard var child: TreeNode = node(of: window) else { return nil }
        while let container = child.parent {
            if container.isAccordion, container.orientation == direction.axis,
                let index = child.indexInParent
            {
                let target = direction.isForward ? index + 1 : index - 1
                if container.children.indices.contains(target) {
                    return firstWindow(in: container.children[target])
                }
            }
            child = container
        }
        return nil
    }

    private func firstWindow(in node: TreeNode) -> WindowID? {
        if let window = node as? WindowNode { return window.id }
        return (node as? Container)?.children.lazy.compactMap { self.firstWindow(in: $0) }.first
    }

    /// Move a window in `direction`, like i3:
    /// - next to a window in a container split that way: swap with it
    /// - next to a container: go into it (at its end)
    /// - at the edge of its container: move out, next to the container, into the nearest
    ///   ancestor split that way
    /// - no such ancestor: wrap the whole workspace and put the window at that edge
    /// Returns whether the tree changed. At the edge of the screen nothing happens.
    @discardableResult
    public func move(_ window: WindowID, _ direction: Direction) -> Bool {
        guard let node = node(of: window), windowIDs.count > 1 else { return false }
        let before = notation
        var child: TreeNode = node
        var current = node.parent
        while let container = current {
            if container.orientation == direction.axis, let index = child.indexInParent {
                let target = direction.isForward ? index + 1 : index - 1
                if child === node {
                    if container.children.indices.contains(target) {
                        let neighbour = container.children[target]
                        if let inner = neighbour as? Container {
                            move(node, into: inner, at: inner.children.count)
                        } else {
                            // Swap: positions count from before the node is taken out.
                            move(node, into: container, at: direction.isForward ? index + 2 : index - 1)
                        }
                        return notation != before
                    }
                } else {
                    move(node, into: container, at: direction.isForward ? index + 1 : index)
                    return notation != before
                }
            }
            child = container
            current = container.parent
        }
        // No container split this way has room: wrap the workspace, unless it is split this way
        // already (then the window is at the edge of the screen).
        guard root.orientation != direction.axis else { return false }
        node.parent?.removeChild(node)
        let rest = Container(orientation: root.orientation, children: root.children)
        rest.isAccordion = root.isAccordion
        root.isAccordion = false
        root.orientation = direction.axis
        node.weight = 1  // half the screen next to the rest
        root.setChildren(direction.isForward ? [rest, node] : [node, rest])
        normalize()
        return notation != before
    }
}
