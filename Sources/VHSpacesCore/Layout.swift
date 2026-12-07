// Turning a tree into window frames.

/// One gap setting, named as in the config's `[gaps]` table.
public enum GapSide: String, CaseIterable, Hashable, Sendable {
    case innerHorizontal = "inner.horizontal"
    case innerVertical = "inner.vertical"
    case left = "outer.left"
    case right = "outer.right"
    case top = "outer.top"
    case bottom = "outer.bottom"
}

/// A gap that differs on some displays: `outer.top = [{ monitor.main = 16 }, 24]`. The first
/// one for a side whose display matches wins over the plain value.
public struct GapOverride: Hashable, Sendable {
    public var side: GapSide
    public var display: DisplayPattern
    public var value: Double

    public init(_ side: GapSide, on display: DisplayPattern, _ value: Double) {
        self.side = side
        self.display = display
        self.value = value
    }
}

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

    /// The gaps with one side set to `value`.
    public func setting(_ side: GapSide, to value: Double) -> Gaps {
        var copy = self
        switch side {
        case .innerHorizontal: copy.innerHorizontal = max(0, value)
        case .innerVertical: copy.innerVertical = max(0, value)
        case .left: copy.left = max(0, value)
        case .right: copy.right = max(0, value)
        case .top: copy.top = max(0, value)
        case .bottom: copy.bottom = max(0, value)
        }
        return copy
    }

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
    ///
    /// A window with a known minimum size (an app that refuses to get smaller) gets at least that
    /// much along its container's direction, and the others share the rest by their weights. When
    /// the minimums do not fit, the weights alone decide, and the app overlaps its neighbours.
    public func layout(
        in area: Rect, gaps: Gaps = .none, accordionPadding: Double = accordionStep,
        minimums: [WindowID: Size] = [:]
    ) -> [WindowID: Rect] {
        var frames: [WindowID: Rect] = [:]
        let context = LayoutContext(gaps: gaps, padding: accordionPadding, minimums: minimums)
        layOut(root, in: gaps.content(of: area).rounded, context, into: &frames)
        return frames
    }

    private struct LayoutContext {
        var gaps: Gaps
        var padding: Double
        var minimums: [WindowID: Size]

        /// The smallest length `node` can take along the horizontal or vertical axis.
        func minimum(of node: TreeNode, horizontal: Bool) -> Double {
            if let window = node as? WindowNode {
                let size = minimums[window.id]
                return (horizontal ? size?.width : size?.height)?.rounded(.up) ?? 0
            }
            guard let container = node as? Container, !container.children.isEmpty else { return 0 }
            let children = container.children.map { minimum(of: $0, horizontal: horizontal) }
            let largest = children.max() ?? 0
            let along = (container.orientation == .horizontal) == horizontal
            guard along else { return largest }
            let extra = Double(children.count - 1)
            if container.isAccordion { return largest + padding * extra }
            let gap = (horizontal ? gaps.innerHorizontal : gaps.innerVertical).rounded()
            return children.reduce(0, +) + gap * extra
        }
    }

    /// Lengths that add up to `available`: by weight, but each at least its minimum when they
    /// all fit.
    private static func lengths(available: Double, weights: [Double], minimums: [Double]) -> [Double] {
        let weights = weights.map { max(0, $0) }
        func share(_ total: Double, among indices: [Int]) -> [Int: Double] {
            let weight = indices.reduce(0) { $0 + weights[$1] }
            return Dictionary(
                uniqueKeysWithValues: indices.map {
                    ($0, weight > 0 ? total * weights[$0] / weight : total / Double(indices.count))
                })
        }
        let all = Array(weights.indices)
        var result = share(available, among: all)
        guard minimums.reduce(0, +) <= available else { return all.map { result[$0] ?? 0 } }
        var fixed: Set<Int> = []
        while let short = all.first(where: { !fixed.contains($0) && (result[$0] ?? 0) < minimums[$0] }) {
            fixed.insert(short)
            let rest = all.filter { !fixed.contains($0) }
            let left = available - fixed.reduce(0) { $0 + minimums[$1] }
            result = share(left, among: rest)
            for index in fixed { result[index] = minimums[index] }
        }
        return all.map { result[$0] ?? 0 }
    }

    private func layOut(
        _ node: TreeNode, in rect: Rect, _ context: LayoutContext, into frames: inout [WindowID: Rect]
    ) {
        let gaps = context.gaps
        let padding = context.padding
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
                layOut(child, in: childRect, context, into: &frames)
            }
            return
        }
        let count = container.children.count
        let gap = (horizontal ? gaps.innerHorizontal : gaps.innerVertical).rounded()
        let total = horizontal ? rect.width : rect.height
        let available = max(0, total - gap * Double(count - 1))
        let shares = Self.lengths(
            available: available, weights: container.children.map(\.weight),
            minimums: container.children.map { context.minimum(of: $0, horizontal: horizontal) })

        var offset = horizontal ? rect.minX : rect.minY
        for (position, child) in container.children.enumerated() {
            let isLast = position == count - 1
            let end = horizontal ? rect.maxX : rect.maxY
            let length = isLast ? max(0, end - offset) : shares[position].rounded(.down)
            let childRect =
                horizontal
                ? Rect(x: offset, y: rect.minY, width: length, height: rect.height)
                : Rect(x: rect.minX, y: offset, width: rect.width, height: length)
            layOut(child, in: childRect, context, into: &frames)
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
