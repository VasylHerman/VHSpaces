// Turning a tree into window frames.

/// Space around and between windows, in points.
public struct Gaps: Hashable, Sendable, Codable {
    /// Between neighbouring windows.
    public var inner: Double
    /// Between the windows and the edges of the screen.
    public var outer: Double

    public init(inner: Double = 0, outer: Double = 0) {
        self.inner = max(0, inner)
        self.outer = max(0, outer)
    }

    public static let none = Gaps()
}

extension Workspace {
    /// How far each window of an accordion is shifted from the one before, in points.
    public static let accordionStep = 30.0

    /// The frame of every window when the tree fills `area` (usually the screen's visible frame).
    ///
    /// Each container splits its length among its children by their weights, minus the inner gaps.
    /// Frames are whole points: the remainder of the division goes to the last child, so the
    /// frames exactly fill the area and never overlap.
    public func layout(in area: Rect, gaps: Gaps = .none) -> [WindowID: Rect] {
        var frames: [WindowID: Rect] = [:]
        let content = area.insetBy(gaps.outer)
        layOut(root, in: content.rounded, gap: gaps.inner.rounded(), into: &frames)
        return frames
    }

    private func layOut(
        _ node: TreeNode, in rect: Rect, gap: Double, into frames: inout [WindowID: Rect]
    ) {
        if let window = node as? WindowNode {
            frames[window.id] = rect
            return
        }
        guard let container = node as? Container, !container.children.isEmpty else { return }
        let horizontal = container.orientation == .horizontal
        if container.isAccordion {
            // Every child gets the whole area but for a strip per sibling, shifted by one strip
            // each, so the edges of the others show.
            let count = Double(container.children.count)
            let total = horizontal ? rect.width : rect.height
            let step = min(Self.accordionStep, (total / (2 * count)).rounded(.down))
            let length = total - step * (count - 1)
            for (position, child) in container.children.enumerated() {
                let offset = step * Double(position)
                let childRect =
                    horizontal
                    ? Rect(x: rect.minX + offset, y: rect.minY, width: length, height: rect.height)
                    : Rect(x: rect.minX, y: rect.minY + offset, width: rect.width, height: length)
                layOut(child, in: childRect, gap: gap, into: &frames)
            }
            return
        }
        let count = container.children.count
        let total = horizontal ? rect.width : rect.height
        let available = max(0, total - gap * Double(count - 1))
        let totalWeight = container.children.reduce(0) { $0 + max(0, $1.weight) }

        var offset = horizontal ? rect.minX : rect.minY
        for (position, child) in container.children.enumerated() {
            let isLast = position == count - 1
            let end = horizontal ? rect.maxX : rect.maxY
            let fraction =
                totalWeight > 0 ? max(0, child.weight) / totalWeight : 1 / Double(count)
            let length = isLast ? max(0, end - offset) : (available * fraction).rounded(.down)
            let childRect =
                horizontal
                ? Rect(x: offset, y: rect.minY, width: length, height: rect.height)
                : Rect(x: rect.minX, y: offset, width: rect.width, height: length)
            layOut(child, in: childRect, gap: gap, into: &frames)
            offset += length + gap
        }
    }
}

extension Rect {
    /// Edges rounded to whole points.
    var rounded: Rect {
        let minX = self.minX.rounded()
        let minY = self.minY.rounded()
        return Rect(
            x: minX, y: minY, width: maxX.rounded() - minX, height: maxY.rounded() - minY)
    }
}
