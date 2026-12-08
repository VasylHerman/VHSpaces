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
