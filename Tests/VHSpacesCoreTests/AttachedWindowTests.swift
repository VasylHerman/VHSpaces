import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)
private let dialogFrame = Rect(x: 400, y: 300, width: 300, height: 150)

@MainActor
private final class Harness {
    let fake = FakeWindowSystem(screen: screen)
    let reconciler: Reconciler
    let handler: CommandHandler

    init() {
        reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        handler = CommandHandler(
            reconciler: reconciler, settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    }

    func settle() {
        for _ in 1...10 {
            fake.deliverEvents()
            guard reconciler.reconcileIfNeeded() != nil else { return }
        }
        Issue.record("reconcile loop did not settle")
    }

    func frame(_ id: WindowID) -> Rect { fake.windows().first { $0.id == id }?.frame ?? .zero }
    func isParked(_ id: WindowID) -> Bool { Parking.isParked(frame(id), on: fake.visibleFrames()) }

    func dialog(_ app: AppInfo, focus: Bool = true) -> WindowID {
        fake.openWindow(app: app, frame: dialogFrame, kind: .dialog, focus: focus)
    }
}

@MainActor
@Suite("Dialogs and panels")
struct AttachedWindowTests {
    @Test("a dialog goes with its app's workspace: hidden with it and put back where it was")
    func hiddenWithWorkspace() {
        let h = Harness()
        let editor = h.fake.openWindow(app: .textEdit)
        h.reconciler.start()
        let dialog = h.dialog(.textEdit)
        h.settle()
        #expect(h.reconciler.attached[dialog] == "1")
        #expect(h.frame(dialog) == dialogFrame, "never tiled or moved while shown")
        #expect(h.reconciler.workspace.notation == "h[\(editor.rawValue)]")
        h.reconciler.show("2")
        h.settle()
        #expect(h.isParked(dialog) && h.isParked(editor))
        h.reconciler.show("1")
        h.settle()
        #expect(h.frame(dialog) == dialogFrame)
        let state = h.handler.debugState().windows.first { $0.id == dialog }
        #expect(state?.workspace == "1" && state?.managed == false && state?.target == nil)
    }

    @Test("a dialog of an app whose window is on a hidden workspace is hidden with it")
    func appOnHiddenWorkspace() {
        let h = Harness()
        let terminal = h.fake.openWindow(app: .terminal)
        let editor = h.fake.openWindow(app: .textEdit)
        h.reconciler.start()
        h.reconciler.move(editor, toWorkspace: "2")
        h.settle()
        let dialog = h.dialog(.textEdit, focus: false)
        h.settle()
        #expect(h.reconciler.attached[dialog] == "2")
        #expect(h.isParked(dialog))
        #expect(h.frame(terminal) == screen)
        #expect(h.handler.debugState().windows.first { $0.id == dialog }?.target != nil, "parked target")
        h.reconciler.show("2")
        h.settle()
        #expect(h.frame(dialog) == dialogFrame, "comes back where it opened")
    }

    @Test("the workspace on screen wins when the app has windows on several")
    func prefersCurrent() {
        let h = Harness()
        let a = h.fake.openWindow(app: .textEdit)
        let b = h.fake.openWindow(app: .textEdit)
        h.reconciler.start()
        h.reconciler.move(a, toWorkspace: "3")
        h.settle()
        let dialog = h.dialog(.textEdit)
        h.settle()
        #expect(h.reconciler.attached[dialog] == "1")
        _ = b
    }

    @Test("a panel of an app with no windows on a workspace stays where it is")
    func lonepanel() {
        let h = Harness()
        _ = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        let picker = h.fake.openWindow(
            app: AppInfo(pid: 77, bundleID: "com.apple.ColorSync", name: "Colors"), frame: dialogFrame,
            kind: .floating)
        h.settle()
        #expect(h.reconciler.attached[picker] == nil)
        h.reconciler.show("2")
        h.settle()
        #expect(h.frame(picker) == dialogFrame)
    }

    @Test("focusing a hidden dialog shows its workspace; a closed one is forgotten")
    func focusAndClose() {
        let h = Harness()
        _ = h.fake.openWindow(app: .terminal)
        let editor = h.fake.openWindow(app: .textEdit)
        h.reconciler.start()
        h.reconciler.move(editor, toWorkspace: "2")
        h.settle()
        let dialog = h.dialog(.textEdit, focus: false)
        h.settle()
        h.fake.userFocus(dialog)
        h.settle()
        #expect(h.reconciler.workspace.name == "2")
        #expect(h.frame(dialog) == dialogFrame)
        h.fake.closeWindow(dialog)
        h.settle()
        #expect(h.reconciler.attached[dialog] == nil)
    }

    @Test("a rescue brings a parked dialog back; so does no longer managing its app")
    func rescue() {
        let h = Harness()
        _ = h.fake.openWindow(app: .terminal)
        let editor = h.fake.openWindow(app: .textEdit)
        h.reconciler.start()
        h.reconciler.move(editor, toWorkspace: "2")
        h.settle()
        let dialog = h.dialog(.textEdit, focus: false)
        h.settle()
        #expect(h.isParked(dialog))
        #expect(WindowRescue.run(h.fake, including: { _ in true }).moved.keys.contains(dialog))
        h.reconciler.reconcile()  // parked again while VHSpaces runs
        #expect(h.isParked(dialog))
        h.reconciler.shouldManage = { $0.app.bundleID != AppInfo.textEdit.bundleID }
        h.reconciler.reconcile()
        #expect(h.reconciler.attached[dialog] == nil)
        #expect(!h.isParked(dialog) && !h.isParked(editor))
    }
}

@MainActor
@Suite("A window that is still being built")
struct LateKindTests {
    @Test("a new window first seen as a panel is tiled once it turns out to be a document window")
    func panelBecomesDocument() {
        let harness = Harness()
        let first = harness.fake.openWindow(app: .textEdit)
        harness.reconciler.start()
        harness.settle()
        let late = harness.fake.openWindow(app: .textEdit, frame: dialogFrame, kind: .dialog, focus: true)
        harness.settle()
        #expect(harness.reconciler.workspace.windowIDs == [first])
        harness.fake.setKind(late, .standard)
        harness.settle()
        #expect(harness.reconciler.workspace.windowIDs == [first, late])
        #expect(harness.frame(late).width == 600)
    }
}
