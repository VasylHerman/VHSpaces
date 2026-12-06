import Testing
import VHSpacesCore
import VHSpacesTestSupport

private func ids(_ numbers: UInt32...) -> [WindowID] { numbers.map(WindowID.init) }
private let w1 = WindowID(1)
private let w2 = WindowID(2)
private let w3 = WindowID(3)
private let w4 = WindowID(4)
private let w5 = WindowID(5)

@Suite("Tree")
struct TreeTests {
    // MARK: Insert

    @Test("inserting 1 to 5 windows next to the last one lines them up")
    func insertSequence() {
        let workspace = Workspace(name: "1")
        #expect(workspace.notation == "h[]")
        var expected: [String] = []
        for n in UInt32(1)...5 {
            workspace.insert(WindowID(n), after: workspace.windowIDs.last)
            expected.append(String(n))
            #expect(workspace.notation == "h[\(expected.joined(separator: " "))]")
            #expect(workspace.invariantViolations().isEmpty)
        }
    }

    @Test("a new window goes right after the focused one, inside its container")
    func insertAfterNeighbour() throws {
        let workspace = try Workspace.make("h[1 v[2 3] 4]")
        workspace.insert(w5, after: w2)
        #expect(workspace.notation == "h[1 v[2 5 3] 4]")
        workspace.insert(WindowID(6), after: w4)
        #expect(workspace.notation == "h[1 v[2 5 3] 4 6]")
    }

    @Test("without a known neighbour the window is appended to the root")
    func insertWithoutNeighbour() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        workspace.insert(w4, after: WindowID(99))
        workspace.insert(w5)
        #expect(workspace.notation == "h[1 v[2 3] 4 5]")
    }

    @Test("inserting a window twice changes nothing")
    func insertTwice() throws {
        let workspace = try Workspace.make("h[1 2]")
        workspace.insert(w1, after: w2)
        #expect(workspace.notation == "h[1 2]")
    }

    // MARK: Remove

    @Test(
        "removing windows shrinks and dissolves containers",
        arguments: [
            ("h[1 2 3]", 2, "h[1 3]"),
            ("h[1 v[2 3]]", 3, "h[1 2]"),
            ("h[1 v[2 h[3 4]]]", 2, "h[1 3 4]"),
            ("h[v[1 2] 3]", 3, "v[1 2]"),
            ("h[1]", 1, "h[]"),
            ("v[1 h[2 v[3 4] 5]]", 5, "v[1 h[2 v[3 4]]]"),
            ("v[1 h[2 v[3 4]]]", 1, "h[2 v[3 4]]"),
        ])
    func remove(tree: String, window: UInt32, expected: String) throws {
        let workspace = try Workspace.make(tree)
        workspace.remove(WindowID(window))
        #expect(workspace.notation == expected)
        #expect(!workspace.contains(WindowID(window)))
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test("removing an unknown window changes nothing")
    func removeUnknown() throws {
        let workspace = try Workspace.make("h[1 2]")
        workspace.remove(WindowID(9))
        #expect(workspace.notation == "h[1 2]")
    }

    @Test("removing every window leaves an empty root")
    func removeAll() throws {
        let workspace = try Workspace.make("h[1 v[2 3] 4 5]")
        for id in workspace.windowIDs {
            workspace.remove(id)
        }
        #expect(workspace.isEmpty)
        #expect(workspace.notation == "h[]")
    }

    // MARK: Orientation

    @Test(
        "changing the orientation around a window",
        arguments: [
            ("h[1 2 3]", 2, Orientation.vertical, "v[1 2 3]"),
            ("h[1 v[2 3]]", 2, Orientation.horizontal, "h[1 2 3]"),
            ("h[1 v[2 3]]", 1, Orientation.vertical, "v[1 h[2 3]]"),
            ("h[1 2]", 1, Orientation.horizontal, "h[1 2]"),
        ])
    func setOrientation(tree: String, window: UInt32, orientation: Orientation, expected: String)
        throws
    {
        let workspace = try Workspace.make(tree)
        workspace.setOrientation(orientation, around: WindowID(window))
        #expect(workspace.notation == expected)
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test(
        "toggling the root twice restores the layout, however deep it is",
        arguments: [
            ("h[1 v[2 3] 4]", 1), ("v[1 h[2 v[3 4]] 5]", 1), ("h[1 v[2 h[3 4]]]", 1), ("h[v[1 2] 3]", 3),
        ])
    func toggleTwice(tree: String, window: UInt32) throws {
        let workspace = try Workspace.make(tree)
        workspace.toggleOrientation(around: WindowID(window))
        #expect(workspace.invariantViolations().isEmpty)
        workspace.toggleOrientation(around: WindowID(window))
        #expect(workspace.notation == tree)
    }

    @Test(
        "toggling a nested container to its parent's orientation merges it",
        arguments: [
            ("h[1 v[2 3] 4]", 2, "h[1 2 3 4]"),
            ("h[1 v[2 h[3 4]]]", 3, "h[1 v[2 3 4]]"),
            ("h[v[1 2] v[3 4]]", 4, "h[v[1 2] 3 4]"),
        ])
    func toggleMerges(tree: String, window: UInt32, expected: String) throws {
        let workspace = try Workspace.make(tree)
        workspace.toggleOrientation(around: WindowID(window))
        #expect(workspace.notation == expected)
        #expect(workspace.invariantViolations().isEmpty)
    }

    // MARK: Move and wrap

    @Test("moving a window into another container")
    func move() throws {
        let workspace = try Workspace.make("h[1 v[2 3] 4]")
        let container = try #require(workspace.node(of: w2)?.parent)
        workspace.move(try #require(workspace.node(of: w4)), into: container, at: 1)
        #expect(workspace.notation == "h[1 v[2 4 3]]")
        workspace.move(try #require(workspace.node(of: w1)), into: workspace.root, at: 99)
        #expect(workspace.notation == "h[v[2 4 3] 1]")
    }

    @Test("moving within the same container to a later position")
    func moveWithinContainer() throws {
        let workspace = try Workspace.make("h[1 2 3 4]")
        workspace.move(try #require(workspace.node(of: w1)), into: workspace.root, at: 3)
        #expect(workspace.notation == "h[2 3 1 4]")
        workspace.move(try #require(workspace.node(of: w4)), into: workspace.root, at: 0)
        #expect(workspace.notation == "h[4 2 3 1]")
    }

    @Test("a container cannot be moved into itself")
    func moveIntoItself() throws {
        let workspace = try Workspace.make("h[1 v[2 h[3 4]]]")
        let outer = try #require(workspace.node(of: w2)?.parent)
        let inner = try #require(workspace.node(of: w3)?.parent)
        workspace.move(outer, into: inner, at: 0)
        workspace.move(outer, into: outer, at: 0)
        #expect(workspace.notation == "h[1 v[2 h[3 4]]]")
    }

    @Test("wrapping siblings creates a nested container")
    func wrap() throws {
        let workspace = try Workspace.make("h[1 2 3 4]")
        let nodes = try [w2, w3].map { try #require(workspace.node(of: $0)) }
        let container = workspace.wrap(nodes, in: .vertical)
        #expect(container != nil)
        #expect(workspace.notation == "h[1 v[2 3] 4]")
        let same = try [w1, w4].map { try #require(workspace.node(of: $0)) }
        #expect(workspace.wrap(same, in: .horizontal) == nil)  // same orientation: dissolved
        #expect(workspace.notation == "h[1 4 v[2 3]]" || workspace.notation == "h[1 v[2 3] 4]")
    }

    // MARK: Notation

    @Test(
        "notation round-trips",
        arguments: [
            "h[]", "h[1]", "v[1 2]", "h[1 v[2 3]]", "v[1 h[2 v[3 4] 5] 6]", "h[v[1 2] v[3 4]]",
        ])
    func notationRoundTrip(tree: String) throws {
        #expect(try Workspace.make(tree).notation == tree)
    }

    @Test(
        "non-normalized or broken notation is rejected",
        arguments: [
            "h[1 h[2 3]]", "h[v[1]]", "h[1 v[]]", "x[1]", "h[1", "1", "h[1] 2",
        ])
    func notationRejected(tree: String) {
        #expect(throws: Workspace.NotationError.self) { try Workspace.make(tree) }
    }

    @Test("windows are listed in tree order")
    func windowOrder() throws {
        let workspace = try Workspace.make("v[3 h[1 v[5 2]] 4]")
        #expect(workspace.windowIDs == ids(3, 1, 5, 2, 4))
    }
}
