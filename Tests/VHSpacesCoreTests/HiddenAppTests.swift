import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
@Suite("automatically-unhide-macos-hidden-apps")
struct HiddenAppTests {
    @MainActor
    private func setUp(allow: Set<String> = []) -> (FakeWindowSystem, Reconciler) {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        if !allow.isEmpty {
            reconciler.shouldManage = { allow.contains($0.app.bundleID ?? "") }
        }
        _ = fake.openWindow(app: .textEdit)
        _ = fake.openWindow(app: .safari)
        reconciler.start()
        fake.deliverEvents()
        return (fake, reconciler)
    }

    @Test("off: a hidden app stays hidden")
    func off() {
        let (fake, _) = setUp()
        fake.hideApp(AppInfo.textEdit.pid)
        fake.deliverEvents()
        #expect(fake.hiddenApps() == [AppInfo.textEdit.pid])
    }

    @Test("on: a hidden app is shown again at once, and apps hidden before are shown when it is set")
    func on() {
        let (fake, reconciler) = setUp()
        fake.hideApp(AppInfo.safari.pid)
        fake.deliverEvents()
        reconciler.unhidesHiddenApps = true
        #expect(fake.hiddenApps().isEmpty, "hidden before the setting")
        fake.hideApp(AppInfo.textEdit.pid)
        fake.deliverEvents()
        #expect(fake.hiddenApps().isEmpty)
    }

    @Test("only apps VHSpaces manages, and never in dry run")
    func onlyManaged() {
        let (fake, reconciler) = setUp(allow: ["com.apple.TextEdit"])
        reconciler.unhidesHiddenApps = true
        fake.hideApp(AppInfo.safari.pid)
        fake.deliverEvents()
        #expect(fake.hiddenApps() == [AppInfo.safari.pid])
        reconciler.dryRun = true
        fake.hideApp(AppInfo.textEdit.pid)
        fake.deliverEvents()
        #expect(fake.hiddenApps().contains(AppInfo.textEdit.pid))
    }

    @Test("the config reads it")
    func config() throws {
        #expect(try Config.parse("automatically-unhide-macos-hidden-apps = true").unhidesHiddenApps)
        let off = try Config.parse("automatically-unhide-macos-hidden-apps = false")
        #expect(!off.unhidesHiddenApps && off.ignored.isEmpty)
    }
}

@MainActor
@Suite("Hidden apps in the layout")
struct HiddenLayoutTests {
    private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

    @MainActor
    private func settle(_ fake: FakeWindowSystem, _ reconciler: Reconciler) {
        for _ in 0..<5 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
    }

    @Test("a hidden app's windows give their space back and return to their place")
    func givesSpaceBack() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .textEdit)
        let c = fake.openWindow(app: .textEdit)
        let d = fake.openWindow(app: .safari)
        reconciler.start()
        settle(fake, reconciler)
        let before = reconciler.workspace.notation
        #expect(reconciler.workspace.windowIDs == [a, b, c, d])
        fake.hideApp(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace.windowIDs == [a, d])
        let frame = fake.windows().first { $0.id == a }?.frame
        #expect(frame.map { $0.width > 500 } == true, "two windows share the screen")
        fake.unhide(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace.windowIDs == [a, b, c, d], "in their order, between the others")
        #expect(reconciler.workspace.notation == before)
    }

    @Test("windows on a hidden workspace stay parked and go back to that workspace")
    func otherWorkspace() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let text = fake.openWindow(app: .textEdit)
        let safari = fake.openWindow(app: .safari)
        reconciler.start()
        settle(fake, reconciler)
        reconciler.move(text, toWorkspace: "3")
        settle(fake, reconciler)
        let parked = fake.windows().first { $0.id == text }?.frame
        fake.hideApp(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace(named: "3")?.windowIDs.isEmpty != false)
        #expect(fake.windows().first { $0.id == text }?.frame == parked, "not rescued onto the screen")
        fake.unhide(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace(named: "3")?.windowIDs == [text])
        #expect(reconciler.workspace.windowIDs == [safari], "not pulled onto the current workspace")
    }

    @Test("a window closed while hidden is forgotten; a floating one comes back floating")
    func closedAndFloating() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let text = fake.openWindow(app: .textEdit)
        let other = fake.openWindow(app: .textEdit)
        _ = fake.openWindow(app: .safari)
        reconciler.start()
        settle(fake, reconciler)
        reconciler.toggleFloating(other)
        settle(fake, reconciler)
        fake.hideApp(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        fake.closeWindow(text)
        settle(fake, reconciler)
        fake.unhide(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace.floating == [other])
        #expect(!reconciler.workspace.contains(text))
    }

    @Test("focus that reaches a set-aside window before its app is shown still follows it")
    func focusFirst() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let text = fake.openWindow(app: .textEdit)
        _ = fake.openWindow(app: .safari)
        reconciler.start()
        settle(fake, reconciler)
        reconciler.move(text, toWorkspace: "4")
        settle(fake, reconciler)
        fake.hideApp(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        fake.userFocus(text)
        settle(fake, reconciler)
        #expect(reconciler.workspace.name == "1", "still hidden: nothing to show")
        fake.unhide(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace.name == "4")
        #expect(reconciler.workspace.windowIDs == [text])
    }

    @Test("a minimized window restored from another workspace goes back to its own, in its place")
    func minimized() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .textEdit)
        let c = fake.openWindow(app: .safari)
        reconciler.start()
        settle(fake, reconciler)
        fake.setMinimized(b, true)
        settle(fake, reconciler)
        #expect(reconciler.workspace.windowIDs == [a, c])
        reconciler.show("3")
        settle(fake, reconciler)
        let other = fake.openWindow(app: .terminal)
        settle(fake, reconciler)
        fake.setMinimized(b, false)
        fake.userFocus(b)
        settle(fake, reconciler)
        #expect(reconciler.workspace.name == "1", "restoring it shows its workspace")
        #expect(reconciler.workspace.windowIDs == [a, b, c])
        #expect(reconciler.workspace(named: "3")?.windowIDs == [other])
    }

    @Test("windows that were all of their workspace come back to its layout, not the default")
    func emptiedWorkspaceKeepsLayout() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        reconciler.newWorkspaceAccordion = true
        let a = fake.openWindow(app: .textEdit)
        let b = fake.openWindow(app: .textEdit)
        reconciler.start()
        settle(fake, reconciler)
        reconciler.workspace.changeLayout([.tiles], around: a)
        reconciler.reconcile()
        let tiled = reconciler.workspace.notation
        #expect(tiled == "h[\(a.rawValue) \(b.rawValue)]")
        fake.hideApp(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace.windowIDs.isEmpty)
        fake.unhide(AppInfo.textEdit.pid)
        settle(fake, reconciler)
        #expect(reconciler.workspace.notation == tiled)
    }
}
