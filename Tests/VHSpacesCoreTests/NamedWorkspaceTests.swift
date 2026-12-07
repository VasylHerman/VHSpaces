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
private func names(_ reconciler: Reconciler) -> [String] { reconciler.workspaces.map(\.name) }

@MainActor
@Suite("Named workspaces")
struct NamedWorkspaceTests {
    @Test("names are 1 to 16 letters, digits, - or _")
    func validNames() {
        for name in ["1", "S", "mail", "web-2", "a_b", "Пошта", "abcdefghijklmnop"] {
            #expect(WorkspaceName.isValid(name), "\(name)")
        }
        for name in ["", "a b", "a/b", "abcdefghijklmnopq", "w:1", "#"] {
            #expect(!WorkspaceName.isValid(name), "\(name)")
        }
    }

    @Test("a new name creates the workspace; s and S are the same one, named as first written")
    func createdOnUse() {
        let (fake, handler, a, b) = setUp()
        let reconciler = handler.reconciler
        #expect(handler.execute(.moveNodeToWorkspace("Mail")).ok)
        settle(fake, handler)
        #expect(names(reconciler) == ["1", "2", "3", "4", "5", "6", "7", "8", "9", "Mail"])
        #expect(reconciler.workspace(named: "mail")?.windowIDs == [a])
        #expect(handler.execute(.workspace("MAIL")).ok)
        settle(fake, handler)
        #expect(reconciler.workspace.name == "Mail")
        #expect(reconciler.status.map(\.workspace) == ["Mail"])
        #expect(fake.focusedWindowID() == a)
        _ = b
    }

    @Test("a workspace not in the list goes away when it is empty and not on a display")
    func removedWhenUnused() {
        let (fake, handler, a, _) = setUp()
        let reconciler = handler.reconciler
        #expect(handler.execute(.workspace("S")).ok)
        settle(fake, handler)
        #expect(names(reconciler).last == "S", "current, so it stays while empty")
        #expect(handler.execute(.workspace(1)).ok)
        settle(fake, handler)
        #expect(!names(reconciler).contains("S"))

        // With a window it stays while hidden, and goes once the window leaves.
        #expect(handler.execute(.moveNodeToWorkspace("S")).ok)
        settle(fake, handler)
        #expect(names(reconciler).contains("S"))
        #expect(handler.execute(.workspace("S")).ok)
        settle(fake, handler)
        #expect(handler.execute(.moveNodeToWorkspace(1)).ok)
        settle(fake, handler)
        #expect(handler.execute(.workspace(1)).ok)
        settle(fake, handler)
        #expect(!names(reconciler).contains("S"))
        #expect(reconciler.workspace(named: "1")?.contains(a) == true)
    }

    @Test("the fixed workspaces stay, in their order, even when empty")
    func fixedList() {
        let (fake, handler, a, b) = setUp()
        let reconciler = handler.reconciler
        #expect(handler.execute(.moveNodeToWorkspace("x")).ok)
        settle(fake, handler)
        reconciler.setFixed(["S", "1", "M"])
        settle(fake, handler)
        #expect(names(reconciler) == ["S", "1", "M", "x"])
        #expect(reconciler.workspace(named: "1")?.windowIDs == [b])
        #expect(reconciler.workspace(named: "x")?.windowIDs == [a])
        _ = fake
    }

    @Test("a rule with a name opens the app's windows there")
    func ruleWithName() {
        let (fake, handler, _, _) = setUp()
        let reconciler = handler.reconciler
        reconciler.rule = { window, _ in
            window.app.bundleID == "com.apple.Music"
                ? WindowRule(app: "com.apple.Music", workspace: "M") : nil
        }
        let music = fake.openWindow(app: AppInfo(pid: 77, bundleID: "com.apple.Music", name: "Music"))
        settle(fake, handler)
        #expect(reconciler.workspace(named: "m")?.windowIDs == [music])
        #expect(reconciler.workspace.name == "1")
    }

    @Test("a new display gets a new workspace when every listed one has windows")
    func displayGetsNewWorkspace() {
        let (fake, handler, _, _) = setUp()
        let reconciler = handler.reconciler
        reconciler.setFixed(["1"])
        settle(fake, handler)
        #expect(names(reconciler) == ["1"])
        fake.changeScreens(main: main, others: [right])
        settle(fake, handler)
        #expect(reconciler.displays.map(\.workspace) == ["1", "2"])
        #expect(names(reconciler) == ["1", "2"])
    }
}
