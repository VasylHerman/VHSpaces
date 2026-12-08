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

    @Test("fullscreen fills the display over the gaps, the others keep their places, off puts it back")
    func fullscreen() throws {
        let (fake, handler, windows) = setUp()
        let reconciler = handler.reconciler
        reconciler.gaps = Gaps(inner: 10, outer: 20)
        reconciler.reconcile()
        settle(fake, handler)
        let frame = { (window: WindowID) in fake.windows().first { $0.id == window }?.frame ?? .zero }
        let tiled = windows.map(frame)
        fake.userFocus(windows[1])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("fullscreen")).ok)
        settle(fake, handler)
        let inside = Rect(x: 20, y: 45, width: 1160, height: 760)
        #expect(frame(windows[1]).isClose(to: inside))
        #expect(frame(windows[0]).isClose(to: tiled[0]) && frame(windows[2]).isClose(to: tiled[2]))
        #expect(fake.focusedWindowID() == windows[1])
        #expect(handler.execute(try Command.parse("fullscreen on --no-outer-gaps")).ok)
        settle(fake, handler)
        #expect(frame(windows[1]).isClose(to: main))
        fake.userFocus(windows[2])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("fullscreen on")).ok)
        settle(fake, handler)
        #expect(reconciler.fullscreen.keys.sorted() == [windows[2]], "one per workspace")
        #expect(frame(windows[1]).isClose(to: tiled[1]))
        #expect(handler.execute(try Command.parse("fullscreen")).ok, "toggles off")
        settle(fake, handler)
        #expect(reconciler.fullscreen.isEmpty)
        #expect(windows.map(frame).elementsEqual(tiled) { $0.isClose(to: $1) })
        #expect(throws: CommandError.self) { try Command.parse("fullscreen on off") }
    }

    @Test("a fullscreen window that closes is forgotten")
    func fullscreenClosed() throws {
        let (fake, handler, windows) = setUp()
        fake.userFocus(windows[0])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("fullscreen")).ok)
        fake.closeWindow(windows[0])
        settle(fake, handler)
        #expect(handler.reconciler.fullscreen.isEmpty)
    }

    @Test("macos-native-fullscreen toggles the window, which leaves the layout and comes back")
    func nativeFullscreen() throws {
        let (fake, handler, windows) = setUp()
        let reconciler = handler.reconciler
        fake.userFocus(windows[0])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("macos-native-fullscreen")).ok)
        settle(fake, handler)
        #expect(fake.windows().first { $0.id == windows[0] }?.isFullscreen == true)
        #expect(!reconciler.workspace.contains(windows[0]))
        #expect(handler.execute(try Command.parse("macos-native-fullscreen")).ok, "toggles off")
        settle(fake, handler)
        #expect(fake.windows().first { $0.id == windows[0] }?.isFullscreen == false)
        #expect(reconciler.workspace.contains(windows[0]))
    }

    @Test("focus --boundaries and --boundaries-action")
    func focusBoundaries() throws {
        let (fake, handler, windows) = setUp(displays: 2, windows: 2)
        let reconciler = handler.reconciler
        fake.userFocus(windows[1])
        settle(fake, handler)
        #expect(handler.execute(try Command.parse("move-node-to-monitor right")).ok)
        settle(fake, handler)
        let other = fake.openWindow(app: .textEdit, frame: Rect(x: 1300, y: 100, width: 400, height: 300))
        settle(fake, handler)
        let onRight = Set(reconciler.workspace(named: "2")?.windowIDs ?? [])
        #expect(onRight == [windows[1], other])
        fake.userFocus(windows[0])
        settle(fake, handler)
        // windows[0] alone on the left display, two windows side by side on the right one.
        #expect(handler.execute(try Command.parse("focus --boundaries workspace right")).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == windows[0], "the workspace has no other window")
        #expect(
            !handler.execute(try Command.parse("focus --boundaries workspace --boundaries-action fail right"))
                .ok)
        #expect(
            handler.execute(try Command.parse("focus --boundaries-action wrap-around-all-monitors left")).ok)
        settle(fake, handler)
        let rightmost = reconciler.layoutFrames().filter { onRight.contains($0.key) }.max {
            $0.value.minX < $1.value.minX
        }?.key
        #expect(fake.focusedWindowID() == rightmost)
        #expect(
            handler.execute(try Command.parse("focus --boundaries-action wrap-around-the-workspace right")).ok
        )
        settle(fake, handler)
        #expect(
            fake.focusedWindowID() != rightmost && onRight.contains(fake.focusedWindowID() ?? windows[0]),
            "wraps to the left of its own workspace, not to the other display")
        #expect(handler.execute(try Command.parse("focus left")).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == windows[0], "without options focus crosses displays")
    }

    @Test("focus toward an empty workspace on the next display focuses that display")
    func focusEmptyDisplay() throws {
        let (fake, handler, windows) = setUp(displays: 2, windows: 2)
        let reconciler = handler.reconciler
        fake.userFocus(windows[1])
        settle(fake, handler)
        let empty = reconciler.displays[1].workspace
        #expect(reconciler.workspace(named: empty)?.hasNoWindows ?? true)
        #expect(handler.execute(try Command.parse("focus right")).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == empty, "the right display's workspace is current")
        #expect(handler.execute(try Command.parse("focus right")).ok, "past the last display: nothing")
        #expect(reconciler.workspace.name == empty)
        #expect(handler.execute(try Command.parse("focus left")).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        #expect(handler.execute(try Command.parse("focus --boundaries workspace right")).ok)
        #expect(reconciler.workspace.name == "1", "--boundaries workspace stays")
    }
}
