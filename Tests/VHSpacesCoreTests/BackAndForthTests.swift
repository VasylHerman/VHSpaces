import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1440, height: 875)
private let right = Rect(x: 1440, y: -100, width: 1920, height: 1055)

@MainActor
private func setUp(others: [Rect] = []) -> (FakeWindowSystem, CommandHandler, a: WindowID, b: WindowID) {
    let fake = FakeWindowSystem(screen: main)
    fake.otherScreens = others
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let a = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 600, height: 400))
    let b = fake.openWindow(app: .textEdit, frame: Rect(x: 200, y: 100, width: 600, height: 400))
    handler.reconciler.start()
    fake.userFocus(a)
    settle(fake, handler)
    return (fake, handler, a, b)
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

@MainActor
@Suite("Workspace back and forth")
struct BackAndForthTests {
    @Test("goes to the previous workspace and back again")
    func oneDisplay() {
        let (fake, handler, a, b) = setUp()
        let reconciler = handler.reconciler
        // Nothing before the first switch: nothing happens.
        #expect(handler.execute(.workspaceBackAndForth).ok)
        #expect(reconciler.workspace.name == "1")
        fake.userFocus(b)
        settle(fake, handler)
        #expect(handler.execute(.moveNodeToWorkspace(4)).ok)
        #expect(handler.execute(.workspace(4)).ok)
        settle(fake, handler)
        #expect(handler.execute(.workspaceBackAndForth).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        #expect(fake.focusedWindowID() == a)
        #expect(handler.execute(.workspaceBackAndForth).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "4")
        #expect(fake.focusedWindowID() == b)
    }

    @Test("a previous workspace on another display gets focus there")
    func twoDisplays() {
        let (fake, handler, _, _) = setUp(others: [right])
        let reconciler = handler.reconciler
        #expect(handler.execute(.focusMonitor(.direction(.right), wrapAround: true)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "2")
        #expect(handler.execute(.workspaceBackAndForth).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "1")
        #expect(reconciler.displays.map(\.workspace) == ["1", "2"])
    }

    @Test("a previous workspace that went away comes back empty")
    func removed() {
        let (fake, handler, _, _) = setUp()
        let reconciler = handler.reconciler
        #expect(handler.execute(.workspace("mail")).ok)
        settle(fake, handler)
        #expect(handler.execute(.workspace(1)).ok)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "mail") == nil)
        #expect(handler.execute(.workspaceBackAndForth).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "mail")
    }
}
