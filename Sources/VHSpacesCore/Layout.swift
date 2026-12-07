// Turning a tree into window frames.

/// Space around and between windows, in points.
public struct Gaps: Hashable, Sendable, Codable {
    /// Between windows side by side.
    public var innerHorizontal: Double
    /// Between stacked windows.
    public var innerVertical: Double
    /// Between the windows and each edge of the screen.
    public var left: Double
    public var right: Double
    public var top: Double
    public var bottom: Double

    /// The same gap between windows, and the same gap at every edge.
    public init(inner: Double = 0, outer: Double = 0) {
        self.init(horizontal: inner, vertical: inner, left: outer, right: outer, top: outer, bottom: outer)
    }

    public init(
        horizontal: Double, vertical: Double, left: Double, right: Double, top: Double, bottom: Double
    ) {
        innerHorizontal = max(0, horizontal)
        innerVertical = max(0, vertical)
        self.left = max(0, left)
        self.right = max(0, right)
        self.top = max(0, top)
        self.bottom = max(0, bottom)
    }

    public static let none = Gaps()

    /// `area` without the outer gaps.
    func content(of area: Rect) -> Rect {
        Rect(
            x: area.minX + left, y: area.minY + top,
            width: max(0, area.width - left - right), height: max(0, area.height - top - bottom))
    }
}

extension Workspace {
    /// How far each window of an accordion is shifted from the one before, in points, unless the
    /// config's `accordion-padding` says otherwise.
    public static let accordionStep = 30.0

    /// The frame of every window when the tree fills `area` (usually the screen's visible frame).
    ///
    /// Each container splits its length among its children by their weights, minus the inner gaps.
    /// Frames are whole points: the remainder of the division goes to the last child, so the
    /// frames exactly fill the area and never overlap.
    public func layout(in area: Rect, gaps: Gaps = .none, accordionPadding: Double = accordionStep)
        -> [WindowID: Rect]
    {
        var frames: [WindowID: Rect] = [:]
        layOut(root, in: gaps.content(of: area).rounded, gaps: gaps, padding: accordionPadding, into: &frames)
        return frames
    }

    private func layOut(
        _ node: TreeNode, in rect: Rect, gaps: Gaps, padding: Double, into frames: inout [WindowID: Rect]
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
            let step = min(max(0, padding), (total / (2 * count)).rounded(.down))
            let length = total - step * (count - 1)
            for (position, child) in container.children.enumerated() {
                let offset = step * Double(position)
                let childRect =
                    horizontal
                    ? Rect(x: rect.minX + offset, y: rect.minY, width: length, height: rect.height)
                    : Rect(x: rect.minX, y: rect.minY + offset, width: rect.width, height: length)
                layOut(child, in: childRect, gaps: gaps, padding: padding, into: &frames)
            }
            return
        }
        let count = container.children.count
        let gap = (horizontal ? gaps.innerHorizontal : gaps.innerVertical).rounded()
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
            layOut(child, in: childRect, gaps: gaps, padding: padding, into: &frames)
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
