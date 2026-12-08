// The tiling tree of one workspace.
//
// A workspace has a root container. Containers split their area horizontally (children side by
// side) or vertically (children stacked) and hold windows and other containers. The tree is kept
// normalized after every change, so there is exactly one shape for each arrangement:
// - no empty containers (the root may be empty)
// - no container with a single child (the root may have one)
// - no container with the same orientation and layout as its parent (its children belong to
//   the parent)

/// How a container splits its area among its children.
public enum Orientation: String, Hashable, Sendable, Codable {
    /// Children side by side, left to right.
    case horizontal = "h"
    /// Children stacked, top to bottom.
    case vertical = "v"

    public var opposite: Orientation { self == .horizontal ? .vertical : .horizontal }
}

/// A node of the tree: a window or a container.
public class TreeNode {
    /// The container holding this node; nil for the root and for detached nodes.
    public internal(set) weak var parent: Container?
    /// The node's share of its container, relative to its siblings: two siblings with weights 2
    /// and 1 get two thirds and one third. Every node starts at 1; `resize` changes it.
    public internal(set) var weight: Double = 1

    init() {}

    /// Position among the parent's children.
    public var indexInParent: Int? {
        parent?.children.firstIndex { $0 === self }
    }
}

/// A window, the leaf of the tree.
public final class WindowNode: TreeNode {
    public let id: WindowID

    init(id: WindowID) {
        self.id = id
    }
}

/// A container that splits its area among its children.
public final class Container: TreeNode {
    public internal(set) var orientation: Orientation
    /// Children stacked on top of each other, each shifted a little along the orientation, instead
    /// of side by side (`layout accordion`).
    public internal(set) var isAccordion = false
    public private(set) var children: [TreeNode] = []

    init(orientation: Orientation, children: [TreeNode] = []) {
        self.orientation = orientation
        super.init()
        setChildren(children)
    }

    /// Replace the children and point their parent at this container. Children that are dropped
    /// lose their parent link, so a dissolved container is recognisably detached.
    func setChildren(_ nodes: [TreeNode]) {
        for old in children where old.parent === self && !nodes.contains(where: { $0 === old }) {
            old.parent = nil
        }
        children = nodes
        for node in nodes {
            node.parent = self
        }
    }

    /// The average weight of the children: what a newcomer gets, so it takes an equal share.
    var averageWeight: Double {
        children.isEmpty ? 1 : children.reduce(0) { $0 + $1.weight } / Double(children.count)
    }

    func insert(_ node: TreeNode, at index: Int) {
        children.insert(node, at: index)
        node.parent = self
    }

    func removeChild(_ node: TreeNode) {
        children.removeAll { $0 === node }
        if node.parent === self {
            node.parent = nil
        }
    }
}

/// One workspace: a named tiling tree, and the floating windows that belong to it but are not
/// tiled.
public final class Workspace {
    public let name: String
    public let root: Container
    private var index: [WindowID: WindowNode] = [:]
    /// Windows on this workspace that the layout never moves, in the order they started floating.
    public private(set) var floating: [WindowID] = []

    public init(name: String, orientation: Orientation = .horizontal) {
        self.name = name
        self.root = Container(orientation: orientation)
    }

    // MARK: - Queries

    public var isEmpty: Bool { index.isEmpty }

    /// Whether the window is in the tree (tiled).
    public func contains(_ window: WindowID) -> Bool { index[window] != nil }

    /// Whether the window is on this workspace, tiled or floating.
    public func holds(_ window: WindowID) -> Bool { contains(window) || floating.contains(window) }

    /// No windows at all, tiled or floating.
    public var hasNoWindows: Bool { index.isEmpty && floating.isEmpty }

    /// How an empty workspace lays out the windows it gets; does nothing once it has any.
    public func startEmpty(orientation: Orientation, accordion: Bool) {
        guard isEmpty else { return }
        root.orientation = orientation
        root.isAccordion = accordion
    }

    /// Add a floating window; does nothing if the workspace already holds it.
    public func addFloating(_ window: WindowID) {
        guard !holds(window) else { return }
        floating.append(window)
    }

    public func removeFloating(_ window: WindowID) {
        floating.removeAll { $0 == window }
    }

    /// Window IDs in tree order: left to right, top to bottom.
    public var windowIDs: [WindowID] {
        var result: [WindowID] = []
        func walk(_ node: TreeNode) {
            if let window = node as? WindowNode {
                result.append(window.id)
            } else if let container = node as? Container {
                container.children.forEach(walk)
            }
        }
        walk(root)
        return result
    }

    /// The tree node of a window.
    public func node(of window: WindowID) -> WindowNode? { index[window] }

    // MARK: - Changes

    /// Add a window next to `neighbour` (right of it, or below it in a vertical container).
    /// Without a neighbour in this workspace, the window is appended to the root.
    /// Does nothing if the window is already in the tree.
    public func insert(_ window: WindowID, after neighbour: WindowID? = nil) {
        guard index[window] == nil else { return }
        let node = WindowNode(id: window)
        index[window] = node
        if let neighbourNode = neighbour.flatMap({ index[$0] }),
            let parent = neighbourNode.parent,
            let position = neighbourNode.indexInParent
        {
            node.weight = parent.averageWeight
            parent.insert(node, at: position + 1)
        } else {
            node.weight = root.averageWeight
            root.insert(node, at: root.children.count)
        }
        normalize()
    }

    /// Insert a new window just before `neighbour`, in its container; at the end of the root
    /// when the neighbour is not in the tree.
    public func insert(_ window: WindowID, before neighbour: WindowID) {
        guard index[window] == nil else { return }
        guard let neighbourNode = index[neighbour], let parent = neighbourNode.parent,
            let position = neighbourNode.indexInParent
        else { return insert(window) }
        let node = WindowNode(id: window)
        index[window] = node
        node.weight = parent.averageWeight
        parent.insert(node, at: position)
        normalize()
    }

    /// Remove a window. Does nothing if it is not in the tree.
    public func remove(_ window: WindowID) {
        guard let node = index.removeValue(forKey: window) else { return }
        node.parent?.removeChild(node)
        normalize()
    }

    /// Move a node into `container` at `position` (clamped to the valid range).
    /// The container must belong to this workspace; the node must not contain it.
    public func move(_ node: TreeNode, into container: Container, at position: Int) {
        guard node !== container, !isAncestor(node, of: container) else { return }
        let target = min(max(position, 0), container.children.count)
        var adjusted = target
        if node.parent === container, let current = node.indexInParent, current < target {
            adjusted -= 1  // removing the node first shifts later positions left
        }
        let wasSibling = node.parent === container
        node.parent?.removeChild(node)
        if !wasSibling {
            node.weight = container.averageWeight
        }
        container.insert(node, at: min(adjusted, container.children.count))
        normalize()
    }

    /// Set the orientation of the container holding `window` (i3's `layout h|v`).
    ///
    /// Nested containers that would end up with the same orientation flip to the opposite one
    /// instead of being merged, so the arrangement survives and toggling twice restores it.
    /// If the container itself ends up like its parent, it merges into the parent.
    /// Also turns an accordion back into tiles.
    public func setOrientation(_ orientation: Orientation, around window: WindowID) {
        guard let parent = index[window]?.parent, parent.orientation != orientation else { return }
        flip(parent, to: orientation)
        normalize()
    }

    /// Whether the container holding `window` already has that layout; `toggle` never does.
    public func hasLayout(_ change: LayoutChange, around window: WindowID) -> Bool {
        guard let parent = index[window]?.parent else { return false }
        switch change {
        case .set(let orientation): return parent.orientation == orientation
        case .accordion: return parent.isAccordion
        case .tiles: return !parent.isAccordion
        case .toggle: return false
        case .floating: return false
        case .tiling: return true
        }
    }

    /// `layout` with one or more values: the first the container does not have yet, else the
    /// first one (which changes nothing unless it is `toggle`).
    public func changeLayout(_ changes: [LayoutChange], around window: WindowID) {
        guard let change = changes.first(where: { !hasLayout($0, around: window) }) ?? changes.first else {
            return
        }
        switch change {
        case .set(let orientation): setOrientation(orientation, around: window)
        case .toggle: toggleOrientation(around: window)
        case .accordion: setAccordion(true, around: window)
        case .tiles: setAccordion(false, around: window)
        case .floating, .tiling: break  // the reconciler floats windows, not the tree
        }
    }

    /// Stack the windows of the container holding `window` (`layout accordion`), or put them
    /// side by side again (`layout tiles`), keeping the orientation.
    public func setAccordion(_ accordion: Bool, around window: WindowID) {
        guard let parent = index[window]?.parent, parent.isAccordion != accordion else { return }
        parent.isAccordion = accordion
        normalize()
    }

    private func flip(_ container: Container, to orientation: Orientation) {
        container.orientation = orientation
        for case let child as Container in container.children where child.orientation == orientation {
            flip(child, to: orientation.opposite)
        }
    }

    /// Flip the orientation of the container holding `window` (i3's `layout toggle split`).
    public func toggleOrientation(around window: WindowID) {
        guard let parent = index[window]?.parent else { return }
        // An accordion stays one: only the direction it is shifted in changes.
        flip(parent, to: parent.orientation.opposite)
        normalize()
    }

    /// `join-with`: put `window` and its neighbour in `direction` into a new container of the
    /// opposite orientation, at the neighbour's place. The neighbour is the sibling in that
    /// direction of the window or of its nearest container that has one along that axis. Returns
    /// false when there is none.
    @discardableResult
    public func join(_ window: WindowID, _ direction: Direction) -> Bool {
        guard let node = index[window] else { return false }
        var child: TreeNode = node
        while let parent = child.parent {
            if parent.orientation == direction.axis, let position = child.indexInParent {
                let next = position + (direction.isForward ? 1 : -1)
                if parent.children.indices.contains(next) {
                    let target = parent.children[next]
                    node.parent?.removeChild(node)
                    guard let place = target.indexInParent else { return false }
                    let container = Container(orientation: parent.orientation.opposite)
                    container.weight = target.weight
                    parent.removeChild(target)
                    parent.insert(container, at: place)
                    target.weight = 1
                    node.weight = 1
                    container.setChildren(direction.isForward ? [node, target] : [target, node])
                    normalize()
                    return true
                }
            }
            child = parent
        }
        return false
    }

    /// `swap`: exchange the places of two windows of this workspace, each taking the other's size.
    @discardableResult
    public func swap(_ a: WindowID, _ b: WindowID) -> Bool {
        guard a != b, let first = index[a], let second = index[b], let firstParent = first.parent,
            let secondParent = second.parent, let firstIndex = first.indexInParent,
            let secondIndex = second.indexInParent
        else { return false }
        (first.weight, second.weight) = (second.weight, first.weight)
        if firstParent === secondParent {
            var children = firstParent.children
            children.swapAt(firstIndex, secondIndex)
            firstParent.setChildren(children)
        } else {
            var firstChildren = firstParent.children
            var secondChildren = secondParent.children
            firstChildren[firstIndex] = second
            secondChildren[secondIndex] = first
            firstParent.setChildren(firstChildren)
            secondParent.setChildren(secondChildren)
        }
        return true
    }

    /// `flatten-workspace-tree`: every window straight in the root, in their order, with equal
    /// shares. Returns false when there was nothing to flatten.
    @discardableResult
    public func flatten() -> Bool {
        guard root.children.contains(where: { $0 is Container }) else { return false }
        let nodes = windowIDs.compactMap { index[$0] }
        for node in nodes {
            node.parent?.removeChild(node)
            node.weight = 1
        }
        root.setChildren(nodes)
        normalize()
        return true
    }

    // MARK: - Normalization

    /// Restore the invariants described at the top of this file.
    func normalize() {
        normalizeChildren(of: root)
        // A root holding a single container takes over that container's children and
        // orientation, so the root is never a needless wrapper.
        while root.children.count == 1, let only = root.children.first as? Container {
            root.orientation = only.orientation
            root.isAccordion = only.isAccordion

            root.setChildren(only.children)
        }
    }

    private func normalizeChildren(of container: Container) {
        for case let child as Container in container.children {
            normalizeChildren(of: child)
        }
        var result: [TreeNode] = []
        for child in container.children {
            appendFlattened(child, to: &result, parent: container)
        }
        container.setChildren(result)
    }

    /// Append `node` to `list`, dissolving containers that are empty, have one child, or split
    /// the same way as their new parent. Children are already normalized.
    private func appendFlattened(_ node: TreeNode, to list: inout [TreeNode], parent: Container) {
        guard let container = node as? Container else {
            list.append(node)
            return
        }
        switch container.children.count {
        case 0:
            return
        case 1:
            // The child takes the container's place, and its share.
            container.children[0].weight = container.weight
            appendFlattened(container.children[0], to: &list, parent: parent)
        default:
            if container.orientation == parent.orientation, container.isAccordion == parent.isAccordion {
                // The children split the container's share among them, in their proportions.
                let total = container.children.reduce(0) { $0 + $1.weight }
                for child in container.children {
                    child.weight = total > 0 ? container.weight * child.weight / total : container.weight
                    appendFlattened(child, to: &list, parent: parent)
                }
            } else {
                list.append(container)
            }
        }
    }

    private func isAncestor(_ candidate: TreeNode, of node: TreeNode) -> Bool {
        var current = node.parent
        while let container = current {
            if container === candidate { return true }
            current = container.parent
        }
        return false
    }

    // MARK: - Building trees directly

    /// Wrap sibling nodes of this workspace in a new container at the position of the first.
    /// Used by moves (#12) and tests to build nested layouts. Normalizes afterwards, so the
    /// result is nil when the new container was dissolved (e.g. same orientation as its parent).
    @discardableResult
    public func wrap(_ nodes: [TreeNode], in orientation: Orientation) -> Container? {
        guard let first = nodes.first, let parent = first.parent, let position = first.indexInParent
        else { return nil }
        let container = Container(orientation: orientation)
        container.weight = nodes.reduce(0) { $0 + $1.weight } / Double(nodes.count)
        parent.insert(container, at: position)
        for node in nodes {
            node.parent?.removeChild(node)
            container.insert(node, at: container.children.count)
        }
        normalize()
        return container.parent == nil ? nil : container
    }

    // MARK: - Description and checks

    /// Compact notation, e.g. `h[1 v[2 3]]`: orientation, then children; windows by number. An
    /// accordion has an `a` in front: `ah[1 2]`.
    public var notation: String {
        func describe(_ node: TreeNode) -> String {
            if let window = node as? WindowNode {
                return String(window.id.rawValue)
            }
            guard let container = node as? Container else { return "?" }
            let inner = container.children.map(describe).joined(separator: " ")
            let layout = container.isAccordion ? "a" : ""
            return "\(layout)\(container.orientation.rawValue)[\(inner)]"
        }
        return describe(root)
    }

    /// Broken invariants, for tests and diagnostics. Empty when the tree is healthy.
    public func invariantViolations() -> [String] {
        var problems: [String] = []
        var seen: Set<WindowID> = []
        func check(_ node: TreeNode, parent: Container?) {
            if node.parent !== parent {
                problems.append("wrong parent link at \(label(node))")
            }
            if let window = node as? WindowNode {
                if !seen.insert(window.id).inserted {
                    problems.append("window \(window.id) appears twice")
                }
                if index[window.id] !== window {
                    problems.append("window \(window.id) missing from the index")
                }
                return
            }
            guard let container = node as? Container else { return }
            if container !== root {
                if container.children.isEmpty {
                    problems.append("empty container")
                }
                if container.children.count == 1 {
                    problems.append("single-child container around \(label(container.children[0]))")
                }
                if container.orientation == parent?.orientation, container.isAccordion == parent?.isAccordion
                {
                    problems.append("\(container.orientation.rawValue) container inside the same orientation")
                }
            }
            container.children.forEach { check($0, parent: container) }
        }
        check(root, parent: nil)
        if root.children.count == 1, root.children[0] is Container {
            problems.append("root wraps a single container")
        }
        if seen.count != index.count {
            problems.append("index has \(index.count) windows, tree has \(seen.count)")
        }
        return problems
    }

    private func label(_ node: TreeNode) -> String {
        (node as? WindowNode).map { "window \($0.id)" } ?? "container"
    }
}
