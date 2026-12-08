import Foundation
import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)
private let left = Rect(x: 0, y: 25, width: 600, height: 800)
private let right = Rect(x: 600, y: 25, width: 600, height: 800)

/// Fake window system + reconciler + a stand-in for the run loop.
@MainActor
private final class Harness {
    let fake = FakeWindowSystem(screen: screen)
    let workspace = Workspace(name: "1")
    let reconciler: Reconciler
    var requests: [ReconcileUrgency] = []

    init(manage: @escaping (WindowInfo) -> Bool = { _ in true }) {
        reconciler = Reconciler(system: fake, workspace: workspace, shouldManage: manage)
        reconciler.requestReconcile = { [unowned self] in self.requests.append($0) }
    }

    /// Deliver events and reconcile until nothing is left to do, like the run loop would.
    /// Returns how many turns it took; fails the test if it does not settle.
    @discardableResult
    func settle(maxTurns: Int = 10) -> Int {
        for turn in 1...maxTurns {
            fake.deliverEvents()
            guard reconciler.reconcileIfNeeded() != nil else { return turn }
        }
        Issue.record("reconcile loop did not settle in \(maxTurns) turns")
        return maxTurns
    }

    func frame(_ id: WindowID) -> Rect? { fake.windows().first { $0.id == id }?.frame }
}

@MainActor
@Suite("Reconciler")
struct ReconcilerTests {
    @Test("start tiles the windows that already exist")
    func startTilesExisting() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .safari)
        h.reconciler.start()
        #expect(h.workspace.notation == "h[\(a.rawValue) \(b.rawValue)]")
        #expect(h.frame(a) == left)
        #expect(h.frame(b) == right)
    }

    @Test("a new window is tiled next to the focused one")
    func newWindowNextToFocused() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        h.settle()
        h.fake.userFocus(a)
        h.settle()
        let c = h.fake.openWindow(app: .safari)
        h.settle()
        #expect(h.workspace.windowIDs == [a, c, b])
        #expect(h.frame(c) == Rect(x: 400, y: 25, width: 400, height: 800))
    }

    @Test("closing a window gives its space to the others")
    func closeWindow() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        h.settle()
        h.fake.closeWindow(b)
        h.settle()
        #expect(h.workspace.windowIDs == [a])
        #expect(h.frame(a) == screen)
    }

    @Test("a reconcile with nothing changed writes nothing")
    func nothingChanged() {
        let h = Harness()
        h.fake.openWindow(app: .terminal)
        h.fake.openWindow(app: .safari)
        h.reconciler.start()
        h.settle()
        h.fake.clearFrameWrites()
        let result = h.reconciler.reconcile()
        #expect(result.isEmpty)
        #expect(h.fake.frameWrites.isEmpty)
    }

    @Test("our own frame writes come back as events but the loop settles")
    func feedbackSettles() {
        let h = Harness()
        for _ in 0..<5 { h.fake.openWindow(app: .terminal) }
        h.reconciler.start()
        let turns = h.settle()
        #expect(turns <= 3)
        #expect(h.fake.pendingEvents.isEmpty)
        #expect(h.fake.frameWrites.count == 5)
    }

    @Test("an app that refuses a size is not fought")
    func minimumSizeAccepted() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .safari)
        h.fake.setMinimumSize(Size(width: 700, height: 100), of: b)
        h.reconciler.start()
        h.settle()
        #expect(h.frame(b)?.width == 700)
        h.fake.clearFrameWrites()
        h.reconciler.reconcile()
        h.settle()
        #expect(h.fake.frameWrites.isEmpty)
        _ = a
    }

    @Test("a hung app keeps its windows in place")
    func hungAppKeepsWindows() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .safari)
        let c = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        h.settle()
        h.fake.hungApps = [AppInfo.safari.pid]
        h.fake.queue(.windowsChanged(AppInfo.safari.pid))
        h.settle()
        #expect(h.workspace.windowIDs == [a, b, c])
        h.fake.hungApps = []
        h.reconciler.reconcile()
        #expect(h.workspace.windowIDs == [a, b, c])
    }

    @Test("a hung app that quits loses its windows")
    func hungAppQuits() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        h.fake.openWindow(app: .safari)
        h.reconciler.start()
        h.settle()
        h.fake.hungApps = [AppInfo.safari.pid]
        h.fake.quitApp(AppInfo.safari.pid)
        h.fake.hungApps = []
        h.settle()
        #expect(h.workspace.windowIDs == [a])
    }

    @Test("dialogs, minimized and fullscreen windows are not tiled")
    func notTileable() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let dialog = h.fake.openWindow(app: .terminal, kind: .dialog)
        let b = h.fake.openWindow(app: .safari)
        h.reconciler.start()
        h.settle()
        #expect(!h.workspace.contains(dialog))
        h.fake.setMinimized(b, true)
        h.settle()
        #expect(h.workspace.windowIDs == [a])
        #expect(h.frame(a) == screen)
        h.fake.setMinimized(b, false)
        h.settle()
        #expect(h.workspace.windowIDs == [a, b])
        h.fake.setFullscreen(a, true)
        h.settle()
        #expect(h.workspace.windowIDs == [b])
    }

    @Test("only allowed apps are managed")
    func allowlist() {
        let h = Harness(manage: { $0.app.bundleID == "com.apple.TextEdit" })
        let other = h.fake.openWindow(app: .terminal, frame: Rect(x: 50, y: 60, width: 300, height: 200))
        let edit = h.fake.openWindow(app: .textEdit)
        h.reconciler.start()
        h.settle()
        #expect(h.workspace.windowIDs == [edit])
        #expect(h.frame(other) == Rect(x: 50, y: 60, width: 300, height: 200))
        #expect(!h.fake.frameWrites.contains { $0.window == other })
    }

    @Test("dry run computes frames but never writes")
    func dryRun() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        h.reconciler.dryRun = true
        h.reconciler.start()
        #expect(h.fake.frameWrites.isEmpty)
        #expect(h.reconciler.reconcile().writes[a] == screen)
    }

    @Test("moves wait for the user to settle, structural changes do not")
    func urgency() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        h.settle()
        h.requests.removeAll()
        h.fake.userSetFrame(Rect(x: 10, y: 30, width: 500, height: 500), of: a)
        h.fake.deliverEvents()
        #expect(h.requests == [.settle, .settle])
        h.requests.removeAll()
        h.fake.openWindow(app: .safari)
        h.fake.deliverEvents()
        #expect(h.requests.first == .now)
    }

    @Test("a window dragged away snaps back once things settle")
    func dragSnapsBack() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        h.settle()
        h.fake.userSetFrame(Rect(x: 10, y: 30, width: 500, height: 500), of: a)
        h.settle()
        #expect(h.frame(a) == screen)
    }

    @Test("one failing window does not stop the others")
    func failure() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .safari)
        h.fake.failingWindows = [a]
        var failed: [WindowID] = []
        h.reconciler.onWriteFailure = { window, _ in failed.append(window) }
        _ = h.reconcilerStartResult()
        h.settle()
        #expect(failed.contains(a), "the answer reports the failure")
        #expect(h.frame(b) == right)
    }

    @Test("a screen change re-tiles to the new area")
    func screenChange() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        h.reconciler.start()
        h.settle()
        let bigger = Rect(x: 0, y: 25, width: 2560, height: 1415)
        h.fake.changeScreen(to: bigger)
        h.settle()
        #expect(h.frame(a) == bigger)
    }

    @Test("latency is measured from the first event, not set without one")
    func latency() {
        let h = Harness()
        h.reconciler.start()
        #expect(h.reconciler.reconcile().latency == nil)
        h.fake.openWindow(app: .terminal)
        h.fake.deliverEvents()
        let result = h.reconciler.reconcileIfNeeded()
        #expect(result?.latency != nil)
        #expect((result?.latency ?? .zero) >= (result?.duration ?? .zero))
    }

    @Test("gaps are applied")
    func gaps() {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        h.reconciler.gaps = Gaps(inner: 8, outer: 10)
        h.reconciler.start()
        #expect(h.frame(a) == screen.insetBy(10))
    }
}

extension Harness {
    func reconcilerStartResult() -> ReconcileResult {
        reconciler.start()
        return reconciler.reconcile()
    }
}

@MainActor
@Suite("Reconciler pause")
struct ReconcilerPauseTests {
    @Test("paused: events are ignored and nothing is written; resume catches up")
    func pauseResume() {
        let fake = FakeWindowSystem(screen: Rect(x: 0, y: 25, width: 1200, height: 800))
        let workspace = Workspace(name: "1")
        let reconciler = Reconciler(system: fake, workspace: workspace)
        let a = fake.openWindow(app: .terminal)
        reconciler.start()
        reconciler.pause()
        fake.clearFrameWrites()
        let b = fake.openWindow(app: .safari)
        fake.userSetFrame(Rect(x: 10, y: 30, width: 300, height: 300), of: a)
        fake.deliverEvents()
        #expect(!reconciler.needsReconcile)
        #expect(reconciler.reconcile().isEmpty)
        #expect(fake.frameWrites.isEmpty)
        #expect(workspace.windowIDs == [a])

        let result = reconciler.resume()
        #expect(result.added == [b])
        #expect(workspace.windowIDs == [a, b])
        #expect(fake.windows().first { $0.id == a }?.frame == Rect(x: 0, y: 25, width: 600, height: 800))
    }
}

@MainActor
@Suite("Settle delay")
struct SettleDelayTests {
    @Test("moves wait long while a mouse button is down, briefly when an app moves its own window")
    func delay() {
        #expect(ReconcileUrgency.settleDelay(mouseButtonDown: true) == .milliseconds(300))
        #expect(ReconcileUrgency.settleDelay(mouseButtonDown: false) < .milliseconds(100))
        #expect(Reconciler.urgency(of: .windowMoved(WindowID(1))) == .settle)
    }

    @Test("latency counts from the last move while only moves are pending, else from the first event")
    func latencyStart() throws {
        let fake = FakeWindowSystem(screen: Rect(x: 0, y: 25, width: 1200, height: 800))
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let window = fake.openWindow(app: .textEdit)
        reconciler.start()

        // A drag: moves for a while, then the user lets go.
        reconciler.handle(.windowMoved(window))
        Thread.sleep(forTimeInterval: 0.15)
        reconciler.handle(.windowMoved(window))
        let drag = try #require(reconciler.reconcile().latency)
        #expect(drag < .milliseconds(100))

        // Held still before letting go: from the mouse-up.
        reconciler.handle(.windowMoved(window))
        Thread.sleep(forTimeInterval: 0.15)
        reconciler.click(at: Point(x: 10, y: 40))
        let held = try #require(reconciler.reconcile().latency)
        #expect(held < .milliseconds(100))

        // A new window waits for nothing: a move after it does not hide how long it waited.
        reconciler.handle(.windowCreated(window))
        Thread.sleep(forTimeInterval: 0.15)
        reconciler.handle(.windowMoved(window))
        let created = try #require(reconciler.reconcile().latency)
        #expect(created >= .milliseconds(150))
    }
}
