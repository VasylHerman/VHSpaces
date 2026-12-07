import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1200, height: 800)
private let right = Rect(x: 1200, y: 25, width: 1200, height: 800)

@MainActor
private func setUp(displays: Int = 1, windows count: Int = 3) -> (
    FakeWindowSystem, CommandHandler, [WindowID]
) {
    let fake = FakeWindowSystem(screen: main)
    if displays > 1 { fake.otherScreens = [right] }
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let windows = (0..<count).map { _ in
        fake.openWindow(app: .textEdit, frame: Rect(x: 100, y: 100, width: 400, height: 300))
    }
    handler.reconciler.start()
    settle(fake, handler)
    return (fake, handler, windows)
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

@MainActor
@Suite("Window commands")
struct WindowCommandTests {
    @Test("workspace next|prev go along the menu's list, round with --wrap-around")
    func workspaceStep() throws {
        let (_, handler, _) = setUp()
        let reconciler = handler.reconciler
        #expect(handler.execute(try Command.parse("workspace next")).ok)
        #expect(reconciler.workspace.name == "2")
        #expect(handler.execute(try Command.parse("workspace prev")).ok)
        #expect(handler.execute(try Command.parse("workspace prev")).ok)
        #expect(reconciler.workspace.name == "1", "the start of the list: stays")
        #expect(handler.execute(try Command.parse("workspace --wrap-around prev")).ok)
        #expect(reconciler.workspace.name == "9")
    }

    @Test("move-node-to-workspace next and --focus-follows-window")
    func moveNodeStep() throws {
        let (fake, handler, windows) = setUp()
        let reconciler = handler.reconciler
        fake.userFocus(windows[2])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("move-node-to-workspace next")).ok)
        #expect(reconciler.workspace(named: "2")?.windowIDs == [windows[2]])
        #expect(reconciler.workspace.name == "1", "without the flag focus stays")
        fake.userFocus(windows[1])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("move-node-to-workspace --focus-follows-window S")).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "S")
        #expect(fake.focusedWindowID() == windows[1])
    }

    @Test("move-node-to-monitor sends the window to the other display's workspace")
    func moveNodeToMonitor() throws {
        let (fake, handler, windows) = setUp(displays: 2)
        let reconciler = handler.reconciler
        fake.userFocus(windows[0])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("move-node-to-monitor right")).ok)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "2")?.contains(windows[0]) == true)
        #expect(reconciler.workspace.name == "1")
        fake.userFocus(windows[1])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("move-node-to-monitor --focus-follows-window next")).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "2" && fake.focusedWindowID() == windows[1])
    }

    @Test("swap exchanges the places and sizes of two windows")
    func swap() throws {
        let (fake, handler, windows) = setUp()
        let workspace = handler.reconciler.workspace
        let (a, b, c) = (windows[0].rawValue, windows[1].rawValue, windows[2].rawValue)
        #expect(workspace.notation == "h[\(a) \(b) \(c)]")
        fake.userFocus(windows[0])
        settle(fake, handler)
        #expect(handler.execute(.swap(.right)).ok)
        #expect(workspace.notation == "h[\(b) \(a) \(c)]")
        #expect(handler.execute(.swap(.left)).ok)
        #expect(handler.execute(.swap(.left)).ok, "at the edge: nothing")
        #expect(workspace.notation == "h[\(a) \(b) \(c)]")
    }

    @Test("swap across containers keeps the tree's shape")
    func swapNested() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        #expect(workspace.swap(WindowID(1), WindowID(3)))
        #expect(workspace.notation == "h[3 v[2 1]]")
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test("close closes the focused window; --quit-if-last-window quits the app after its last one")
    func close() throws {
        let (fake, handler, windows) = setUp(windows: 2)
        fake.userFocus(windows[0])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("close --quit-if-last-window")).ok)
        settle(fake, handler)
        #expect(fake.windows().map(\.id) == [windows[1]] && fake.quitRequests.isEmpty)
        fake.userFocus(windows[1])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("close --quit-if-last-window")).ok)
        #expect(fake.quitRequests == [AppInfo.textEdit.pid])
    }

    @Test("focus-back-and-forth returns to the window focused before")
    func focusBackAndForth() {
        let (fake, handler, windows) = setUp()
        fake.userFocus(windows[0])
        settle(fake, handler)
        fake.userFocus(windows[2])
        settle(fake, handler)
        #expect(handler.execute(.focusBackAndForth).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == windows[0])
        #expect(handler.execute(.focusBackAndForth).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == windows[2])
    }
}
