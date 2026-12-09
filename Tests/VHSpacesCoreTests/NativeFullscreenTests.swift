import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

/// macOS puts a window in native fullscreen on a Space of its own, and Accessibility lists only
/// the windows of the Space shown. Neither the fullscreen window nor, while it is shown, the
/// desktop's windows are closed.
@MainActor
@Suite("native fullscreen on its own Space")
struct NativeFullscreenTests {
    let fake = FakeWindowSystem(screen: screen)
    let reconciler: Reconciler
    let chrome: WindowID
    let notes: WindowID
    let safari: WindowID

    /// Chrome and Notes on workspace 1, Safari on 2, then Safari goes into native fullscreen and
    /// macOS shows its Space.
    init() {
        reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        chrome = fake.openWindow(app: .terminal)
        notes = fake.openWindow(app: .textEdit)
        safari = fake.openWindow(app: .safari)
        reconciler.start()
        settle()
        reconciler.move(safari, toWorkspace: "2")
        settle()
        fake.setFullscreen(safari, true)
        fake.showFullscreenSpace(of: safari)
        settle()
    }

    func settle() {
        for _ in 1...10 {
            fake.deliverEvents()
            guard reconciler.reconcileIfNeeded() != nil else { return }
        }
        Issue.record("reconcile loop did not settle")
    }

    @Test("in the fullscreen Space the desktop's windows keep their workspace; its own becomes current")
    func enter() {
        #expect(reconciler.workspace(named: "1")?.windowIDs == [chrome, notes])
        #expect(reconciler.workspace.name == "2", "focus is on Safari, whose workspace is 2")
        #expect(reconciler.workspaceOf(safari) == nil, "out of the layout while in fullscreen")
    }

    @Test("switching between the workspaces goes to the desktop and back to the fullscreen Space")
    func switching() {
        reconciler.show("1")
        #expect(fake.focusedWindowID() == chrome || fake.focusedWindowID() == notes)
        fake.showDesktop(focusing: chrome)
        settle()
        #expect(reconciler.workspace.name == "1")
        #expect(reconciler.workspace(named: "1")?.windowIDs == [chrome, notes])

        reconciler.show("2")
        #expect(fake.focusedWindowID() == safari, "focusing it is what makes macOS show its Space")
        fake.showFullscreenSpace(of: safari)
        settle()
        #expect(reconciler.workspace.name == "2")
        #expect(reconciler.workspace(named: "1")?.windowIDs == [chrome, notes])
    }

    @Test("leaving fullscreen puts the window back in its workspace's layout")
    func leave() {
        fake.setFullscreen(safari, false)
        fake.showDesktop(focusing: safari)
        settle()
        #expect(reconciler.workspaceOf(safari)?.name == "2")
        #expect(reconciler.workspace.name == "2")
        #expect(reconciler.workspace(named: "1")?.windowIDs == [chrome, notes])
    }

    @Test("a closed fullscreen window is forgotten; its workspace no longer leads to it")
    func close() {
        reconciler.show("1")
        fake.showDesktop(focusing: chrome)
        settle()
        fake.closeWindow(safari)
        settle()
        reconciler.show("2")
        #expect(fake.focusedWindowID() != safari)
        #expect(reconciler.workspaceOf(safari) == nil)
    }
}

/// Windows already in native fullscreen when VHSpaces starts: it never saw them on the desktop.
@MainActor
@Suite("native fullscreen before VHSpaces starts")
struct NativeFullscreenAtStartTests {
    let fake = FakeWindowSystem(screen: screen)
    let reconciler: Reconciler
    let chrome: WindowID
    let safari: WindowID

    init() {
        reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        chrome = fake.openWindow(app: .terminal)
        safari = fake.openWindow(app: .safari)
        fake.setFullscreen(safari, true)
    }

    func settle() {
        for _ in 1...10 {
            fake.deliverEvents()
            guard reconciler.reconcileIfNeeded() != nil else { return }
        }
        Issue.record("reconcile loop did not settle")
    }

    @Test("one on its own Space joins the workspace its rule names, and showing that workspace shows it")
    func onOtherSpace() {
        reconciler.rule = { window, _ in
            window.app == .safari ? WindowRule(app: "com.apple.Safari", workspace: "2") : nil
        }
        fake.showDesktop(focusing: chrome)
        reconciler.start()
        settle()
        #expect(reconciler.workspace.name == "1")
        #expect(reconciler.workspace(named: "1")?.windowIDs == [chrome])

        reconciler.show("2")
        #expect(fake.focusedWindowID() == safari)
        fake.showFullscreenSpace(of: safari)
        settle()
        #expect(reconciler.workspace.name == "2")

        reconciler.show("1")
        #expect(fake.focusedWindowID() == chrome)
        fake.showDesktop(focusing: chrome)
        settle()
        #expect(reconciler.workspace.name == "1")
        #expect(reconciler.workspace(named: "1")?.windowIDs == [chrome])
    }

    @Test("one in front joins the current workspace, and coming back to it shows it again")
    func inFront() {
        fake.showFullscreenSpace(of: safari)
        reconciler.start()
        settle()
        #expect(reconciler.workspace.name == "1")

        reconciler.show("2")
        fake.showDesktop(focusing: chrome)
        settle()
        reconciler.show("1")
        #expect(fake.focusedWindowID() == safari, "it had focus there last")
    }
}
