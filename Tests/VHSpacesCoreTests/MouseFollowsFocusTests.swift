import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1440, height: 875)
private let right = Rect(x: 1440, y: -100, width: 1920, height: 1055)

/// Two displays, a window on each, the mouse pointer in the middle of the main one.
@MainActor
private func twoDisplays(follow: Bool = true) -> (FakeWindowSystem, CommandHandler, a: WindowID, c: WindowID)
{
    let fake = FakeWindowSystem(screen: main)
    fake.otherScreens = [right]
    let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
    reconciler.mouseFollowsFocus = follow
    let handler = CommandHandler(
        reconciler: reconciler, settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let a = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 600, height: 400))
    let c = fake.openWindow(app: .textEdit, frame: Rect(x: 1600, y: 100, width: 600, height: 400))
    reconciler.start()
    fake.userFocus(a)
    settle(fake, handler)
    fake.mouse = main.center
    return (fake, handler, a, c)
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

@MainActor
@Suite("Mouse follows focus")
struct MouseFollowsFocusTests {
    @Test("focus across the edge, focus-monitor and workspace on another display move the pointer")
    func commandsMoveThePointer() {
        let (fake, handler, _, _) = twoDisplays()
        #expect(handler.execute(.focus(.right)).ok)
        #expect(fake.mouseMoves == [right.center])

        #expect(handler.execute(.focusMonitor(.direction(.left), wrapAround: false)).ok)
        #expect(fake.mouseMoves == [right.center, main.center])

        #expect(handler.execute(.workspace(2)).ok)
        #expect(fake.mouseMoves == [right.center, main.center, right.center])
    }

    @Test("moving the current workspace to another display takes the pointer along")
    func moveWorkspace() {
        let (fake, handler, _, _) = twoDisplays()
        #expect(handler.execute(.moveWorkspaceToMonitor(.next, wrapAround: true)).ok)
        #expect(handler.reconciler.currentDisplay == right)
        #expect(fake.mouseMoves == [right.center])
    }

    @Test("a pointer already on that display, its menu bar included, stays")
    func lazy() {
        let (fake, handler, _, _) = twoDisplays()
        fake.mouse = Point(x: 3000, y: 900)
        #expect(handler.execute(.focus(.right)).ok)
        // The menu bar is above the usable area of the main display.
        fake.mouse = Point(x: 700, y: 10)
        #expect(handler.execute(.focus(.left)).ok)
        #expect(fake.mouseMoves.isEmpty)
    }

    @Test("the same display, or a click or system focus, never moves it")
    func noMove() {
        let (fake, handler, _, c) = twoDisplays()
        #expect(handler.execute(.workspace(3)).ok)  // shown on the main display
        fake.mouse = Point(x: 2000, y: 300)
        handler.reconciler.click(at: fake.mouse)
        fake.userFocus(c)
        settle(fake, handler)
        #expect(handler.reconciler.workspace.name == "2")
        #expect(fake.mouseMoves.isEmpty)
    }

    @Test("off by default and in dry-run mode")
    func off() {
        let (fake, handler, _, _) = twoDisplays(follow: false)
        #expect(handler.execute(.focus(.right)).ok)
        #expect(fake.mouseMoves.isEmpty)

        let (dryFake, dry, _, _) = twoDisplays()
        dry.reconciler.dryRun = true
        #expect(dry.execute(.focusMonitor(.next, wrapAround: true)).ok)
        #expect(dryFake.mouseMoves.isEmpty)
    }
}
