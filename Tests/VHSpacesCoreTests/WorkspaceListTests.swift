import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1440, height: 875)
private let right = Rect(x: 1440, y: -100, width: 1920, height: 1055)

@MainActor
private func settle(_ fake: FakeWindowSystem, _ reconciler: Reconciler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        reconciler.reconcileIfNeeded()
    }
}

@MainActor
@Suite("Workspace list")
struct WorkspaceListTests {
    @Test("fixed workspaces in order, then the others by name, each with its apps")
    func list() {
        let fake = FakeWindowSystem(screen: main)
        fake.otherScreens = [right]
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let a = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 600, height: 400))
        let b = fake.openWindow(app: .textEdit, frame: Rect(x: 200, y: 100, width: 600, height: 400))
        let c = fake.openWindow(app: .safari, frame: Rect(x: 300, y: 100, width: 600, height: 400))
        let d = fake.openWindow(app: .terminal, frame: Rect(x: 400, y: 100, width: 600, height: 400))
        reconciler.start()
        fake.userFocus(a)
        settle(fake, reconciler)
        reconciler.setFixed(["1", "2", "3"])
        reconciler.move(b, toWorkspace: "web")
        reconciler.move(c, toWorkspace: "Mail")
        _ = reconciler.toggleFloating(d)
        settle(fake, reconciler)

        let list = reconciler.workspaceList
        #expect(list.map(\.name) == ["1", "2", "3", "Mail", "web"])
        #expect(list[0].apps == ["Terminal"])  // a tiled and d floating: Terminal once
        #expect(list[0].isCurrent && list[0].display == main)
        #expect(list[1].apps.isEmpty && list[1].display == right && !list[1].isCurrent)
        #expect(list[2].display == nil)
        #expect(list[3].apps == ["Safari"] && list[4].apps == ["TextEdit"])
        #expect(list.filter(\.isCurrent).count == 1)
    }

    @Test("a line: name and apps, cut when long; an empty one on a display names the display")
    func label() {
        let apps = WorkspaceEntry(name: "S", apps: ["Calendar", "Claude"], isCurrent: false, display: nil)
        #expect(apps.label(displayName: "LG") == "S – Calendar, Claude")
        let long = WorkspaceEntry(
            name: "V", apps: ["Code", "Rakuten Viber", "WhatsApp"], isCurrent: false, display: nil)
        #expect(long.label(displayName: nil) == "V – Code, Rakuten Viber, Wha…")
        let shown = WorkspaceEntry(name: "2", apps: [], isCurrent: false, display: right)
        #expect(shown.label(displayName: "LG") == "2 – LG")
        #expect(shown.label(displayName: nil) == "2")
        let hidden = WorkspaceEntry(name: "4", apps: [], isCurrent: false, display: nil)
        #expect(hidden.label(displayName: "LG") == "4")
    }
}
