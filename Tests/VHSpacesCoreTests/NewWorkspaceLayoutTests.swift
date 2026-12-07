import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let wide = Rect(x: 0, y: 25, width: 1440, height: 875)
private let tall = Rect(x: 1440, y: -500, width: 1080, height: 1920)

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

@MainActor
@Suite("New workspace layout")
struct NewWorkspaceLayoutTests {
    @Test("default-root-container-layout and -orientation parse; real mistakes are errors")
    func config() throws {
        let config = try Config.parse(
            "default-root-container-layout = 'accordion'\ndefault-root-container-orientation = 'vertical'")
        #expect(config.newWorkspaceAccordion && config.newWorkspaceOrientation == .vertical)
        #expect(config.ignored.isEmpty)
        let auto = try Config.parse("default-root-container-orientation = 'auto'")
        #expect(!auto.newWorkspaceAccordion && auto.newWorkspaceOrientation == nil)
        #expect(throws: ConfigError.self) { try Config.parse("default-root-container-layout = 'tabs'") }
    }

    @Test("an accordion from the first window; again after the workspace empties; layout keys change it")
    func accordion() {
        let fake = FakeWindowSystem(screen: wide)
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let reconciler = handler.reconciler
        reconciler.newWorkspaceAccordion = true
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .textEdit)
        reconciler.start()
        fake.userFocus(a)
        settle(fake, handler)
        #expect(reconciler.workspace.notation == "ah[\(a.rawValue) \(b.rawValue)]")
        #expect(handler.execute(.layout([.tiles])).ok)
        #expect(reconciler.workspace.notation == "h[\(a.rawValue) \(b.rawValue)]")
        // Emptied and filled again: the configured layout again.
        reconciler.move(a, toWorkspace: "2")
        reconciler.move(b, toWorkspace: "2")
        #expect(reconciler.workspace(named: "2")?.notation == "ah[\(a.rawValue) \(b.rawValue)]")
        reconciler.move(a, toWorkspace: "1")
        #expect(reconciler.workspace(named: "1")?.notation == "ah[\(a.rawValue)]")
    }

    @Test("auto: side by side on a wide display, stacked on a tall one")
    func auto() {
        let fake = FakeWindowSystem(screen: wide)
        fake.otherScreens = [tall]
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let reconciler = handler.reconciler
        let a = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 600, height: 400))
        let b = fake.openWindow(app: .textEdit, frame: Rect(x: 1600, y: 100, width: 600, height: 400))
        let c = fake.openWindow(app: .safari, frame: Rect(x: 1700, y: 200, width: 600, height: 400))
        reconciler.start()
        fake.userFocus(a)
        settle(fake, handler)
        #expect(reconciler.workspace(named: "1")?.notation == "h[\(a.rawValue)]")
        #expect(reconciler.workspace(named: "2")?.notation == "v[\(b.rawValue) \(c.rawValue)]")
    }
}
