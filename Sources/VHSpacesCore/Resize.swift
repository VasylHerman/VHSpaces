// Resizing windows (`resize width +50`) and evening out the sizes again (`balance`).

/// What `resize` changes.
public enum ResizeDimension: String, CaseIterable, Hashable, Sendable, Codable {
    case width, height

    /// The orientation of a container that splits this dimension among its children.
    public var axis: Orientation { self == .width ? .horizontal : .vertical }
}

extension Workspace {
    /// No window gets smaller than this share of its container by resizing.
    static let minimumShare = 0.05

    /// Grow (or shrink, with a negative `delta`) the window's width or height by `delta` points,
    /// as laid out in `frames`. The space comes from its siblings, in proportion to their sizes.
    ///
    /// Like i3, this resizes the nearest node holding the window, the window itself or one of its
    /// containers, whose container splits that dimension. Returns whether the weights changed:
    /// false when no container splits that dimension or the size is already at its limit.
    @discardableResult
    public func resize(
        _ window: WindowID, _ dimension: ResizeDimension, by delta: Double, frames: [WindowID: Rect]
    ) -> Bool {
        guard var node: TreeNode = node(of: window) else { return false }
        // An accordion gives every child the whole length: nothing to resize there.
        while let parent = node.parent, parent.orientation != dimension.axis || parent.isAccordion {
            node = parent
        }
        guard let container = node.parent, container.children.count > 1 else { return false }
        let lengths = container.children.map { length(of: $0, along: dimension, frames: frames) }
        let total = lengths.reduce(0, +)
        guard total > 0, let index = node.indexInParent else { return false }

        let minimum = total * Self.minimumShare
        let largest = total - minimum * Double(lengths.count - 1)
        let current = lengths[index]
        let wanted = min(max(current + delta, minimum), largest)
        guard abs(wanted - current) >= 1 else { return false }

        // Siblings give or take space in proportion to their lengths.
        let others = total - current
        let scale = others > 0 ? (total - wanted) / others : 0
        let count = Double(lengths.count)
        for (position, child) in container.children.enumerated() {
            let newLength = position == index ? wanted : lengths[position] * scale
            child.weight = newLength / total * count
        }
        return true
    }

    /// Give every node of the tree the same weight again, so siblings share space equally.
    /// Returns whether anything changed.
    @discardableResult
    public func balance() -> Bool {
        var changed = false
        func walk(_ node: TreeNode) {
            if node.weight != 1 {
                node.weight = 1
                changed = true
            }
            (node as? Container)?.children.forEach(walk)
        }
        walk(root)
        return changed
    }

    /// The length of a node along a dimension: the extent of its windows' frames.
    private func length(of node: TreeNode, along dimension: ResizeDimension, frames: [WindowID: Rect])
        -> Double
    {
        var low = Double.infinity
        var high = -Double.infinity
        func walk(_ node: TreeNode) {
            if let window = node as? WindowNode, let frame = frames[window.id] {
                low = min(low, dimension == .width ? frame.minX : frame.minY)
                high = max(high, dimension == .width ? frame.maxX : frame.maxY)
            }
            (node as? Container)?.children.forEach(walk)
        }
        walk(node)
        return high > low ? high - low : 0
    }
}
