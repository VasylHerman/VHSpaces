import Testing
import VHSpacesCore
import VHSpacesTestSupport

private func id(_ number: UInt32) -> WindowID { WindowID(number) }

@Suite("join-with and flatten-workspace-tree")
struct JoinFlattenTests {
    @Test(
        "join-with puts the window and its neighbour into a container of the opposite orientation",
        arguments: [
            ("h[1 2 3]", 2, Direction.left, "h[v[1 2] 3]"),
            ("h[1 2 3]", 2, .right, "h[1 v[2 3]]"),
            ("v[1 2]", 2, .up, "h[1 2]"),
            // From a nested window: the neighbour of its container along that axis.
            ("h[1 v[2 3]]", 3, .left, "h[v[1 3] 2]"),
            // A neighbour that is a container of that orientation takes the window in.
            ("h[1 v[2 3]]", 1, .right, "v[1 2 3]"),
        ])
    func join(tree: String, window: UInt32, direction: Direction, expected: String) throws {
        let workspace = try Workspace.make(tree)
        #expect(workspace.join(id(window), direction))
        #expect(workspace.notation == expected)
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test("join-with at the edge changes nothing")
    func joinAtEdge() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        #expect(!workspace.join(id(1), .left))
        #expect(!workspace.join(id(2), .up))
        #expect(workspace.notation == "h[1 v[2 3]]")
    }

    @Test("flatten-workspace-tree puts every window in one row, in order")
    func flatten() throws {
        let workspace = try Workspace.make("h[1 v[2 h[3 4]] 5]")
        #expect(workspace.flatten())
        #expect(workspace.notation == "h[1 2 3 4 5]")
        #expect(!workspace.flatten())
        #expect(workspace.invariantViolations().isEmpty)
    }
}

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
private func threeWindows() -> (FakeWindowSystem, CommandHandler, [WindowID]) {
    let fake = FakeWindowSystem(screen: screen)
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let windows = (0..<3).map { _ in fake.openWindow(app: .textEdit) }
    handler.reconciler.start()
    fake.userFocus(windows[1])
    fake.deliverEvents()
    handler.reconciler.reconcileIfNeeded()
    return (fake, handler, windows)
}

@MainActor
@Suite("Service mode commands")
struct ServiceCommandTests {
    @Test("layout floating tiling switches the focused window between floating and tiled")
    func floatingTiling() throws {
        let (_, handler, windows) = threeWindows()
        let command = try Command.parse("layout floating tiling")
        #expect(handler.execute(command).ok)
        #expect(handler.reconciler.isFloating(windows[1]))
        #expect(handler.execute(command).ok)
        #expect(!handler.reconciler.isFloating(windows[1]))
        // Other values need a tiled window.
        #expect(handler.execute(.layout([.floating])).ok)
        #expect(handler.execute(.layout([.accordion])).error?.contains("floats") == true)
        #expect(handler.execute(.layout([.tiling])).ok)
        #expect(handler.execute(.layout([.accordion])).ok)
        #expect(handler.reconciler.workspace.root.isAccordion)
    }

    @Test("close-all-windows-but-current closes the other windows of the workspace")
    func closeOthers() {
        let (fake, handler, windows) = threeWindows()
        #expect(handler.execute(.toggleFloating).ok)  // floating windows close too
        fake.userFocus(windows[0])
        fake.deliverEvents()
        #expect(handler.execute(.closeAllWindowsButCurrent).result == .string("closed 2 windows"))
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        #expect(fake.windows().map(\.id) == [windows[0]])
        #expect(handler.reconciler.workspace.windowIDs == [windows[0]])
    }

    @Test("join-with and flatten-workspace-tree lay the windows out again")
    func joinAndFlatten() {
        let (fake, handler, windows) = threeWindows()
        #expect(handler.execute(.joinWith(.right)).ok)
        let (a, b, c) = (windows[0].rawValue, windows[1].rawValue, windows[2].rawValue)
        #expect(handler.reconciler.workspace.notation == "h[\(a) v[\(b) \(c)]]")
        #expect(fake.windows().first { $0.id == windows[2] }?.frame.minX == 600)
        #expect(handler.execute(.flattenWorkspaceTree).ok)
        #expect(handler.reconciler.workspace.notation == "h[\(a) \(b) \(c)]")
    }
}
