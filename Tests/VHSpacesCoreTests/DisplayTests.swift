import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1440, height: 875)
private let right = Rect(x: 1440, y: -100, width: 1920, height: 1055)

/// Two displays: two windows on the main one, one on the display to its right.
@MainActor
private func twoDisplays() -> (
    FakeWindowSystem, CommandHandler, a: WindowID, b: WindowID, c: WindowID
) {
    let fake = FakeWindowSystem(screen: main)
    fake.otherScreens = [right]
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let a = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 600, height: 400))
    let b = fake.openWindow(app: .terminal, frame: Rect(x: 200, y: 100, width: 600, height: 400))
    let c = fake.openWindow(app: .textEdit, frame: Rect(x: 1600, y: 100, width: 600, height: 400))
    handler.reconciler.start()
    fake.userFocus(a)
    settle(fake, handler)
    return (fake, handler, a, b, c)
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

@MainActor
private func frame(_ fake: FakeWindowSystem, _ window: WindowID) -> Rect? {
    fake.windows().first { $0.id == window }?.frame
}

@MainActor
private func isParked(_ fake: FakeWindowSystem, _ window: WindowID) -> Bool {
    frame(fake, window).map { Parking.isParked($0, on: fake.visibleFrames()) } ?? false
}

@MainActor
@Suite("Displays")
struct DisplayTests {
    @Test("each display shows its own workspace, laid out in its own area")
    func workspacePerDisplay() throws {
        let (fake, handler, a, b, c) = twoDisplays()
        let reconciler = handler.reconciler
        #expect(
            reconciler.displays == [
                Display(frame: main, workspace: "1"), Display(frame: right, workspace: "2"),
            ])
        #expect(reconciler.workspace(named: "1")?.windowIDs == [a, b])
        #expect(reconciler.workspace(named: "2")?.windowIDs == [c])
        #expect(frame(fake, a) == Rect(x: 0, y: 25, width: 720, height: 875))
        #expect(frame(fake, c) == right)
        #expect(handler.debugState().displays.map(\.workspace) == ["1", "2"])
    }

    @Test("focus on another display makes its workspace the current one")
    func focusFollowsDisplay() {
        let (fake, handler, _, _, c) = twoDisplays()
        fake.userFocus(c)
        settle(fake, handler)
        #expect(handler.reconciler.workspace.name == "2")
        #expect(handler.reconciler.displays.map(\.workspace) == ["1", "2"])
    }

    @Test("workspace N on another display focuses it; a new one opens on the main display")
    func switching() throws {
        let (fake, handler, a, b, c) = twoDisplays()
        // Workspace 2 is on the right display: it just gets focus, nothing moves.
        fake.clearFrameWrites()
        #expect(handler.execute(.workspace(2)).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == c)
        #expect(handler.reconciler.workspace.name == "2")
        #expect(fake.frameWrites.isEmpty)

        // Workspace 3 was never shown: it replaces 1 on the main display, though 2 has focus.
        #expect(handler.execute(.workspace(3)).ok)
        settle(fake, handler)
        #expect(handler.reconciler.displays.map(\.workspace) == ["3", "2"])
        #expect(isParked(fake, a) && isParked(fake, b))
        #expect(!isParked(fake, c))

        // Back to 1: on the main display again; 2 stays on the right one.
        #expect(handler.execute(.workspace(1)).ok)
        settle(fake, handler)
        #expect(handler.reconciler.displays.map(\.workspace) == ["1", "2"])
        #expect(frame(fake, a) == Rect(x: 0, y: 25, width: 720, height: 875))
        #expect(frame(fake, c) == right)
    }

    @Test("a hidden workspace comes back on the display it was last shown on, not the focused one")
    func hiddenWorkspaceKeepsItsDisplay() {
        let (fake, handler, _, _, c) = twoDisplays()
        let reconciler = handler.reconciler
        // Workspace 3 was never shown: from the right display it opens on the main one.
        for name: WorkspaceName in [2, 3] {
            #expect(handler.execute(.workspace(name)).ok)
            settle(fake, handler)
        }
        #expect(reconciler.displays.map(\.workspace) == ["3", "2"])

        // Cycling 1, 2, 3 never moves a workspace to the other display (issue #88).
        for _ in 0..<3 {
            #expect(handler.execute(.workspace(1)).ok)
            settle(fake, handler)
            #expect(reconciler.displays.map(\.workspace) == ["1", "2"])
            #expect(handler.execute(.workspace(2)).ok)
            settle(fake, handler)
            #expect(reconciler.displays.map(\.workspace) == ["1", "2"])
            #expect(reconciler.workspace.name == "2")
            #expect(frame(fake, c) == right)
            #expect(handler.execute(.workspace(3)).ok)
            settle(fake, handler)
            #expect(reconciler.displays.map(\.workspace) == ["3", "2"])
            #expect(reconciler.workspace.name == "3")
        }
    }

    @Test("a hidden workspace follows its display when the display's frame changes")
    func hiddenWorkspaceFollowsResizedDisplay() {
        let (fake, handler, _, _, c) = twoDisplays()
        let reconciler = handler.reconciler
        // Workspace 1 moves to the right display, hiding 2 there.
        #expect(handler.execute(.moveWorkspaceToMonitor(.direction(.right), wrapAround: false)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.last?.workspace == "1")
        let smaller = Rect(x: 1440, y: -100, width: 1920, height: 1000)
        fake.changeScreens(main: main, others: [smaller])
        settle(fake, handler)
        #expect(handler.execute(.workspace(2)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.last?.workspace == "2")
        #expect(frame(fake, c) == smaller)
    }

    @Test("focus crosses to the next display at the edge")
    func focusAcross() {
        let (fake, handler, _, b, c) = twoDisplays()
        fake.userFocus(b)
        settle(fake, handler)
        #expect(handler.execute(.focus(.right)).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == c)
        #expect(handler.reconciler.workspace.name == "2")
        #expect(handler.execute(.focus(.left)).ok)
        settle(fake, handler)
        #expect(fake.focusedWindowID() == b)
        #expect(handler.reconciler.workspace.name == "1")
    }

    @Test("move at the edge of a display takes the window to the next display, focus follows")
    func moveAcross() {
        let (fake, handler, a, b, c) = twoDisplays()
        fake.userFocus(b)
        settle(fake, handler)
        #expect(handler.execute(.move(.right)).ok)
        settle(fake, handler)
        let reconciler = handler.reconciler
        #expect(reconciler.workspace(named: "1")?.windowIDs == [a])
        #expect(reconciler.workspace(named: "2")?.windowIDs == [c, b])
        #expect(reconciler.workspace.name == "2")
        #expect(fake.focusedWindowID() == b)
        #expect(frame(fake, a) == main)
        #expect(frame(fake, b) == Rect(x: 2400, y: -100, width: 960, height: 1055))

        // Moving right again: no display there, nothing changes but the order in the row.
        #expect(handler.execute(.move(.right)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "2")?.windowIDs == [c, b])
    }

    @Test("moving the last window to another display: its workspace becomes current, and back")
    func lastWindowAcross() {
        let (fake, handler, a, b, c) = twoDisplays()
        let reconciler = handler.reconciler
        #expect(handler.execute(.moveNodeToWorkspace(2)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        #expect(fake.focusedWindowID() == b)
        // The last one: macOS keeps it focused, so workspace 2 is current now.
        #expect(handler.execute(.moveNodeToWorkspace(2)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "1")?.hasNoWindows == true)
        #expect(reconciler.workspace.name == "2")
        #expect(fake.focusedWindowID() == b)
        // And back again.
        #expect(handler.execute(.moveNodeToWorkspace(1)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "1")?.windowIDs == [b])
        #expect(reconciler.workspace(named: "2")?.windowIDs == [c, a])
    }

    @Test("with no window of the current workspace focused, commands act on the one macOS focuses")
    func systemFocusCounts() {
        let (fake, handler, a, b, c) = twoDisplays()
        let reconciler = handler.reconciler
        fake.userFocus(c)
        settle(fake, handler)
        reconciler.move(a, toWorkspace: "5")
        reconciler.move(b, toWorkspace: "5")
        settle(fake, handler)
        // Workspace 1 is current and empty; macOS still focuses c on the right display.
        #expect(handler.execute(.focusMonitor(.direction(.left), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        #expect(fake.focusedWindowID() == c)
        #expect(handler.execute(.moveNodeToWorkspace(1)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "1")?.windowIDs == [c])
    }

    @Test("a click on a display makes its workspace current, also on a focused window or the desktop")
    func click() {
        let (fake, handler, a, _, _) = twoDisplays()
        let reconciler = handler.reconciler
        #expect(fake.focusedWindowID() == a)
        // The desktop of the right display: focus stays where it is.
        reconciler.click(at: Point(x: 3000, y: 800))
        settle(fake, handler)
        #expect(reconciler.workspace.name == "2")
        #expect(fake.focusedWindowID() == a)
        // The window that already has focus: macOS sends nothing, the click still counts.
        reconciler.click(at: Point(x: 100, y: 300))
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        // Outside every display's area (the menu bar): nothing changes.
        reconciler.click(at: Point(x: 2000, y: -110))
        #expect(reconciler.workspace.name == "1")
    }

    @Test("a new window joins the workspace of the display it opens on")
    func newWindowOnItsDisplay() {
        let (fake, handler, _, _, c) = twoDisplays()
        let d = fake.openWindow(app: .textEdit, frame: Rect(x: 2000, y: 200, width: 500, height: 400))
        settle(fake, handler)
        #expect(handler.reconciler.workspace(named: "2")?.windowIDs == [c, d])
    }

    @Test("a display that goes away hides its workspace; when it comes back, the workspace does too")
    func unplugAndBack() {
        let (fake, handler, a, _, c) = twoDisplays()
        fake.userFocus(c)
        settle(fake, handler)

        fake.changeScreens(main: main, others: [])
        settle(fake, handler)
        let reconciler = handler.reconciler
        #expect(reconciler.displays == [Display(frame: main, workspace: "1")])
        #expect(reconciler.workspace.name == "1")
        #expect(isParked(fake, c))
        #expect(!isParked(fake, a))
        #expect(handler.execute(.workspace(2)).ok)
        settle(fake, handler)
        #expect(!isParked(fake, c))
        #expect(handler.execute(.workspace(1)).ok)
        settle(fake, handler)

        fake.changeScreens(main: main, others: [right])
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["1", "2"])
        #expect(frame(fake, c) == right)
    }

    @Test("a display that comes back shows the workspace it showed last, not an earlier one")
    func backToLastWorkspace() {
        let (fake, handler, _, _, _) = twoDisplays()
        // Workspace 3 opens on the main display; move it to the right one, then show 1 again.
        #expect(handler.execute(.workspace(3)).ok)
        settle(fake, handler)
        #expect(handler.execute(.moveWorkspaceToMonitor(.direction(.right), wrapAround: false)).ok)
        settle(fake, handler)
        #expect(handler.execute(.workspace(1)).ok)
        settle(fake, handler)
        let d = fake.openWindow(app: .textEdit, frame: Rect(x: 1700, y: 100, width: 600, height: 400))
        settle(fake, handler)
        #expect(handler.reconciler.displays.map(\.workspace) == ["1", "3"])

        fake.changeScreens(main: main, others: [])
        settle(fake, handler)
        fake.changeScreens(main: main, others: [right])
        settle(fake, handler)
        #expect(handler.reconciler.displays.map(\.workspace) == ["1", "3"])
        #expect(frame(fake, d) == right)
    }

    @Test("every change of the current workspace is reported, once, whatever made it")
    func workspaceChangeReported() {
        let (fake, handler, _, b, c) = twoDisplays()
        let reconciler = handler.reconciler
        var reported: [String] = []
        reconciler.onStatusChange = { status in
            reported.append(status.first { $0.isCurrent }?.workspace ?? "-")
        }

        fake.userFocus(c)  // a click on the other display
        settle(fake, handler)
        #expect(handler.execute(.focus(.left)).ok)  // focus across displays
        settle(fake, handler)
        fake.userFocus(b)
        settle(fake, handler)
        #expect(handler.execute(.move(.right)).ok)  // move across displays, focus follows
        settle(fake, handler)
        #expect(handler.execute(.workspace(3)).ok)  // a new workspace, on the main display
        settle(fake, handler)
        #expect(handler.execute(.workspace(1)).ok)  // a hidden one, back on its display
        settle(fake, handler)
        #expect(handler.execute(.workspace(3)).ok)
        settle(fake, handler)
        #expect(handler.execute(.workspace(2)).ok)  // a shown one on the other display
        settle(fake, handler)
        fake.changeScreens(main: main, others: [])  // the display with focus goes away
        settle(fake, handler)
        #expect(reported == ["2", "1", "2", "3", "1", "3", "2", "3"])
        #expect(reconciler.status.map(\.workspace) == ["3"])
        #expect(reported.last == reconciler.workspace.name)
    }

    @Test("status lists the displays left to right, the current one marked")
    func statusOrder() {
        let left = Rect(x: -1920, y: 0, width: 1920, height: 1080)
        let fake = FakeWindowSystem(screen: main)
        fake.otherScreens = [right, left]
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let reconciler = handler.reconciler
        #expect(reconciler.status.map(\.workspace) == ["1"])
        _ = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 600, height: 400))
        reconciler.start()
        settle(fake, handler)
        // Main display: 1; right: 2; left: 3.
        #expect(reconciler.status.map(\.workspace) == ["3", "1", "2"])
        #expect(reconciler.status.map(\.isCurrent) == [false, true, false])
        #expect(handler.execute(.workspace(2)).ok)
        settle(fake, handler)
        #expect(reconciler.status.map(\.isCurrent) == [false, false, true])
    }

    @Test("move-workspace-to-monitor takes the workspace along, focus too; the old display gets an empty one")
    func moveWorkspaceAcross() {
        let (fake, handler, a, b, c) = twoDisplays()
        fake.userFocus(b)
        settle(fake, handler)
        let reconciler = handler.reconciler
        #expect(handler.execute(.moveWorkspaceToMonitor(.direction(.right), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["3", "1"])
        #expect(reconciler.workspace.name == "1")
        #expect(fake.focusedWindowID() == b)
        #expect(frame(fake, a).map { $0.intersection(right) == $0 } == true)
        #expect(frame(fake, b).map { $0.intersection(right) == $0 } == true)
        #expect(isParked(fake, c))

        // next, from the rightmost display, wraps around to the main one.
        #expect(handler.execute(.moveWorkspaceToMonitor(.next, wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["1", "3"])
        #expect(frame(fake, a).map { $0.intersection(main) == $0 } == true)
        #expect(fake.focusedWindowID() == b)
        // Nothing to the left of the main display.
        #expect(handler.execute(.moveWorkspaceToMonitor(.direction(.left), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["1", "3"])
    }

    @Test("a floating window moves with its workspace, at the same place on the display")
    func floatingMovesAlong() throws {
        let (fake, handler, _, b, _) = twoDisplays()
        let float = fake.openWindow(app: .textEdit, frame: Rect(x: 300, y: 200, width: 400, height: 300))
        settle(fake, handler)
        fake.userFocus(float)
        settle(fake, handler)
        #expect(handler.execute(.toggleFloating).ok)
        settle(fake, handler)
        fake.userFocus(b)
        settle(fake, handler)
        let before = try #require(frame(fake, float))
        #expect(handler.execute(.moveWorkspaceToMonitor(.next, wrapAround: true)).ok)
        settle(fake, handler)
        let after = try #require(frame(fake, float))
        #expect(after.size == before.size)
        #expect(after.minX - right.minX == before.minX - main.minX)
        #expect(after.minY - right.minY == before.minY - main.minY)
    }

    @Test("with one display, moving a workspace or focusing a display does nothing")
    func oneDisplay() {
        let fake = FakeWindowSystem(screen: main)
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let a = fake.openWindow(app: .terminal)
        handler.reconciler.start()
        fake.userFocus(a)
        settle(fake, handler)
        fake.clearFrameWrites()
        #expect(handler.execute(.moveWorkspaceToMonitor(.next, wrapAround: true)).ok)
        #expect(handler.execute(.focusMonitor(.direction(.right), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(fake.frameWrites.isEmpty)
        #expect(handler.reconciler.displays.map(\.workspace) == ["1"])
        // summon-workspace is workspace: a hidden one replaces the current one.
        #expect(handler.execute(.summonWorkspace(4)).ok)
        settle(fake, handler)
        #expect(handler.reconciler.displays.map(\.workspace) == ["4"])
        #expect(isParked(fake, a))
    }

    @Test("summon-workspace brings a workspace from another display; that display gets an empty one")
    func summonAcross() {
        let (fake, handler, a, _, c) = twoDisplays()
        let reconciler = handler.reconciler
        #expect(handler.execute(.summonWorkspace(2)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["2", "3"])
        #expect(reconciler.workspace.name == "2")
        #expect(frame(fake, c) == main)
        #expect(fake.focusedWindowID() == c)
        #expect(isParked(fake, a))
        // A hidden workspace is just shown on this display.
        #expect(handler.execute(.summonWorkspace(1)).ok)
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["1", "3"])
        #expect(!isParked(fake, a))
        #expect(isParked(fake, c))
    }

    @Test("focus-monitor makes the other display's workspace current, also an empty one")
    func focusDisplay() {
        let (fake, handler, a, _, c) = twoDisplays()
        let reconciler = handler.reconciler
        #expect(handler.execute(.focusMonitor(.direction(.right), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "2")
        #expect(fake.focusedWindowID() == c)
        #expect(handler.execute(.focusMonitor(.next, wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        #expect(fake.focusedWindowID() == a)

        // Workspace 2 comes to the main display; the right one is left with empty workspace 3.
        #expect(handler.execute(.summonWorkspace(2)).ok)
        settle(fake, handler)
        #expect(handler.execute(.focusMonitor(.direction(.right), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "3")
        #expect(reconciler.displays.map(\.workspace) == ["2", "3"])
        #expect(handler.execute(.focusMonitor(.direction(.left), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "2")
        #expect(fake.focusedWindowID() == c)
    }

    @Test("a new display gets the first empty workspace")
    func newDisplay() {
        let fake = FakeWindowSystem(screen: main)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        _ = fake.openWindow(app: .terminal)
        reconciler.start()
        fake.changeScreens(main: main, others: [right])
        fake.deliverEvents()
        reconciler.reconcileIfNeeded()
        #expect(reconciler.displays.map(\.workspace) == ["1", "2"])
    }

    @Test("when the Dock or the resolution changes, every display keeps its workspace")
    func framesChange() {
        let (fake, handler, a, _, _) = twoDisplays()
        let smaller = Rect(x: 0, y: 25, width: 1440, height: 800)
        fake.changeScreens(main: smaller, others: [right])
        settle(fake, handler)
        #expect(handler.reconciler.displays.map(\.workspace) == ["1", "2"])
        #expect(frame(fake, a)?.height == 800)
    }
}
