import VHSpacesCore

/// Build workspaces from the compact notation `Workspace.notation` prints, e.g. `h[1 v[2 3]]`,
/// using only the public API. Numbers are window IDs.
extension Workspace {
    public enum NotationError: Error, Equatable {
        case invalid(String)
    }

    public static func make(_ notation: String, name: String = "1") throws -> Workspace {
        var parser = NotationParser(text: notation)
        let tree = try parser.parseContainer()
        guard parser.atEnd else { throw NotationError.invalid("trailing text in \(notation)") }
        let workspace = Workspace(name: name, orientation: tree.orientation)
        for id in tree.windowIDs {
            workspace.insert(WindowID(id), after: workspace.windowIDs.last)
        }
        // Pre-order: each nested container's windows are still contiguous siblings when wrapped.
        func build(_ node: ParsedNode, in container: Container) {
            guard case .container(let orientation, let children) = node else { return }
            let nodes = workspace.topLevelNodes(for: node, in: container)
            guard let wrapped = workspace.wrap(nodes, in: orientation) else { return }
            for child in children {
                build(child, in: wrapped)
            }
        }
        for child in tree.children {
            build(child, in: workspace.root)
        }
        guard workspace.notation == notation.normalizedNotation else {
            throw NotationError.invalid("\(notation) is not normalized; it builds \(workspace.notation)")
        }
        return workspace
    }

    /// The children of `container` holding the windows of `node`.
    fileprivate func topLevelNodes(for node: ParsedNode, in container: Container) -> [TreeNode] {
        let ids = Set(node.windowIDs.map(WindowID.init))
        return container.children.filter { child in
            !Set(windowIDs(under: child)).isDisjoint(with: ids)
        }
    }

    fileprivate func windowIDs(under node: TreeNode) -> [WindowID] {
        if let window = node as? WindowNode { return [window.id] }
        return (node as? Container)?.children.flatMap(windowIDs(under:)) ?? []
    }
}

private indirect enum ParsedNode {
    case window(UInt32)
    case container(Orientation, [ParsedNode])

    var windowIDs: [UInt32] {
        switch self {
        case .window(let id): [id]
        case .container(_, let children): children.flatMap(\.windowIDs)
        }
    }
}

private struct ParsedRoot {
    var orientation: Orientation
    var children: [ParsedNode]
    var windowIDs: [UInt32] { children.flatMap(\.windowIDs) }
}

private struct NotationParser {
    var text: Substring

    init(text: String) { self.text = Substring(text) }

    var atEnd: Bool {
        mutating get {
            skipSpaces()
            return text.isEmpty
        }
    }

    mutating func parseContainer() throws -> ParsedRoot {
        guard case .container(let orientation, let children) = try parseNode() else {
            throw Workspace.NotationError.invalid("the root must be a container, e.g. h[1 2]")
        }
        return ParsedRoot(orientation: orientation, children: children)
    }

    mutating func parseNode() throws -> ParsedNode {
        skipSpaces()
        if let first = text.first, first.isNumber {
            let digits = text.prefix(while: \.isNumber)
            text = text.dropFirst(digits.count)
            guard let id = UInt32(digits) else { throw Workspace.NotationError.invalid(String(digits)) }
            return .window(id)
        }
        guard let letter = text.first, let orientation = Orientation(rawValue: String(letter)) else {
            throw Workspace.NotationError.invalid("expected h, v or a number at '\(text)'")
        }
        text = text.dropFirst()
        guard text.first == "[" else { throw Workspace.NotationError.invalid("expected [ after \(letter)") }
        text = text.dropFirst()
        var children: [ParsedNode] = []
        while true {
            skipSpaces()
            if text.first == "]" {
                text = text.dropFirst()
                return .container(orientation, children)
            }
            guard !text.isEmpty else { throw Workspace.NotationError.invalid("missing ]") }
            children.append(try parseNode())
        }
    }

    mutating func skipSpaces() {
        text = text.drop { $0 == " " }
    }
}

extension String {
    /// Collapse repeated spaces, so `h[ 1  2 ]` compares equal to `h[1 2]`.
    fileprivate var normalizedNotation: String {
        var result = ""
        for character in self where !(character == " " && (result.last == " " || result.last == "[")) {
            result.append(character)
        }
        return result.replacing(" ]", with: "]")
    }
}
