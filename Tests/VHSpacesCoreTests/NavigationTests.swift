import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 0, width: 1200, height: 800)

@Suite("Move")
struct MoveTests {
    @Test(
        "moving a window follows i3",
        arguments: [
            // swap with a neighbouring window
            ("h[1 2 3]", 2, Direction.right, "h[1 3 2]"),
            ("h[1 2 3]", 2, .left, "h[2 1 3]"),
            ("h[1 v[2 3]]", 3, .up, "h[1 v[3 2]]"),
            // into a neighbouring container, at its end
            ("h[1 v[2 3]]", 1, .right, "v[2 3 1]"),
            ("h[v[1 2] 3]", 3, .left, "v[1 2 3]"),
            // out of its container, next to it in the nearest ancestor split that way
            ("h[1 v[2 3]]", 2, .left, "h[1 2 3]"),
            ("h[1 v[2 3]]", 3, .right, "h[1 2 3]"),
            ("h[1 v[2 3]]", 2, .right, "h[1 3 2]"),
            ("h[1 v[2 h[3 4]]]", 3, .left, "h[1 3 v[2 4]]"),
            ("h[1 v[2 h[3 4]]]", 4, .right, "h[1 v[2 3] 4]"),
            // no ancestor split that way: wrap the workspace
            ("h[1 v[2 3]]", 2, .up, "v[2 h[1 3]]"),
            ("h[1 v[2 3]]", 3, .down, "v[h[1 2] 3]"),
            ("v[1 2]", 1, .left, "h[1 2]"),
            ("v[1 2]", 2, .right, "h[1 2]"),
        ])
    func moves(tree: String, window: UInt32, direction: Direction, expected: String) throws {
        let workspace = try Workspace.make(tree)
        #expect(workspace.move(WindowID(window), direction))
        #expect(workspace.notation == expected)
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test(
        "at the edge of the screen nothing changes",
        arguments: [
            ("h[1 2 3]", 1, Direction.left),
            ("h[1 2 3]", 3, .right),
            ("v[1 2]", 1, .up),
            ("h[1 v[2 3]]", 1, .left),
            ("h[1]", 1, .up),
        ])
    func edges(tree: String, window: UInt32, direction: Direction) throws {
        let workspace = try Workspace.make(tree)
        #expect(!workspace.move(WindowID(window), direction))
        #expect(try workspace.notation == Workspace.make(tree).notation)
    }

    @Test("moving back and forth returns to the start")
    func backAndForth() throws {
        let workspace = try Workspace.make("h[1 2 3]")
        workspace.move(WindowID(1), .right)
        workspace.move(WindowID(1), .left)
        #expect(workspace.notation == "h[1 2 3]")
    }

    @Test("random moves keep the tree healthy and every window in it", arguments: 0..<20)
    func randomMoves(seed: Int) throws {
        let workspace = try Workspace.make("h[1 v[2 h[3 4]] 5]")
        var state = UInt64(seed) &+ 0x9E37_79B9
        for _ in 0..<200 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let window = WindowID(UInt32(state >> 33) % 5 + 1)
            let direction = Direction.allCases[Int(state >> 40) % 4]
            workspace.move(window, direction)
            #expect(workspace.invariantViolations().isEmpty)
        }
        #expect(workspace.windowIDs.sorted() == (1...5).map { WindowID(UInt32($0)) })
    }
}

@Suite("Focus")
struct FocusTests {
    private func neighbour(_ tree: String, _ window: UInt32, _ direction: Direction) throws -> UInt32? {
        let frames = try Workspace.make(tree).layout(in: screen, gaps: Gaps(inner: 8, outer: 8))
        return Navigation.neighbour(of: WindowID(window), direction, in: frames)?.rawValue
    }

    @Test(
        "focus goes to the nearest window in that direction",
        arguments: [
            ("h[1 2 3]", 2, Direction.left, 1),
            ("h[1 2 3]", 2, .right, 3),
            ("h[1 v[2 3]]", 3, .left, 1),
            ("h[1 v[2 3]]", 3, .up, 2),
            ("h[1 v[2 3]]", 2, .down, 3),
            ("h[1 v[2 3]]", 1, .right, 2),  // both overlap equally: the first in the tree
            ("v[h[1 2] 3]", 3, .up, 1),
            ("h[v[1 2] v[3 h[4 5]]]", 2, .right, 4),  // lined up with 4, not with 3
            ("h[v[1 2] v[3 h[4 5]]]", 5, .left, 4),
        ] as [(String, UInt32, Direction, UInt32)])
    func neighbours(tree: String, window: UInt32, direction: Direction, expected: UInt32) throws {
        #expect(try neighbour(tree, window, direction) == expected)
    }

    @Test(
        "focus at the edge of the screen does not wrap",
        arguments: [
            ("h[1 2 3]", 1, Direction.left), ("h[1 2 3]", 3, .right), ("h[1 2 3]", 2, .up),
            ("h[1 v[2 3]]", 2, .up), ("h[1 v[2 3]]", 3, .down), ("h[1]", 1, .left),
        ] as [(String, UInt32, Direction)])
    func edges(tree: String, window: UInt32, direction: Direction) throws {
        #expect(try neighbour(tree, window, direction) == nil)
    }
}
