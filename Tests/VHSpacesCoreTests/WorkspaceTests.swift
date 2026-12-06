import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)
private let left = Rect(x: 0, y: 25, width: 600, height: 800)
private let right = Rect(x: 600, y: 25, width: 600, height: 800)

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

    @discardableResult
    func settle() -> Int {
        for turn in 1...10 {
            fake.deliverEvents()
            guard reconciler.reconcileIfNeeded() != nil else { return turn }
        }
        Issue.record("reconcile loop did not settle")
        return 10
    }

    func run(_ line: String) -> IPCResponse {
        let words = line.split(separator: " ").map(String.init)
        return handler.handle(IPCRequest(command: words[0], args: Array(words.dropFirst())))
    }

    func frame(_ id: WindowID) -> Rect? { fake.windows().first { $0.id == id }?.frame }

    func isParked(_ id: WindowID) -> Bool {
        frame(id).map { Parking.isParked($0, on: fake.visibleFrames()) } ?? false
    }

    func notation(_ name: String) -> String? { reconciler.workspace(named: name)?.notation }
}

@MainActor
@Suite("Workspaces")
struct WorkspaceTests {
    /// Two windows on workspace 1, a third moved to workspace 2.
    private func threeWindows() -> (Harness, WindowID, WindowID, WindowID) {
        let h = Harness()
        let a = h.fake.openWindow(app: .terminal)
        let b = h.fake.openWindow(app: .safari)
        let c = h.fake.openWindow(app: .safari)
        h.reconciler.start()
        h.settle()
        #expect(h.run("move-node-to-workspace 2") == .success())
        h.settle()
        return (h, a, b, c)
    }

    @Test("there are workspaces 1 to 9 and 1 is shown first")
    func names() {
        let h = Harness()
        #expect(h.reconciler.workspaces.map(\.name) == (1...9).map(String.init))
        #expect(h.reconciler.workspace.name == "1")
        #expect(h.handler.debugState().currentWorkspace == "1")
    }

    @Test("move-node-to-workspace parks the window and focuses its neighbour")
    func moveNode() {
        let (h, a, b, c) = threeWindows()
        #expect(h.notation("1") == "h[\(a.rawValue) \(b.rawValue)]")
        #expect(h.notation("2") == "h[\(c.rawValue)]")
        #expect(h.isParked(c))
        #expect(h.frame(a) == left && h.frame(b) == right)
        #expect(h.fake.focusedWindowID() == b)
        #expect(h.reconciler.workspace.name == "1")
        let state = h.handler.debugState()
        #expect(state.workspaces.map(\.name) == ["1", "2"])
        #expect(state.windows.first { $0.id == c }?.workspace == "2")
    }

    @Test("switching shows the workspace's windows, parks the others, and focuses the last focused")
    func switchWorkspace() {
        let (h, a, b, c) = threeWindows()
        h.fake.clearFrameWrites()
        #expect(h.run("workspace 2") == .success())
        h.settle()
        #expect(h.reconciler.workspace.name == "2")
        #expect(h.frame(c) == screen)
        #expect(h.isParked(a) && h.isParked(b))
        #expect(h.fake.focusedWindowID() == c)
        #expect(h.fake.frameWrites.first?.window == c, "the new workspace is laid out first")
        #expect(h.fake.frameWrites.count == 3, "one write per window, no loop")

        h.fake.userFocus(a)  // back on 1, focus a, then away and back
        h.settle()
        #expect(h.reconciler.workspace.name == "1")
        #expect(h.run("workspace 2") == .success())
        h.settle()
        #expect(h.run("workspace 1") == .success())
        h.settle()
        #expect(h.fake.focusedWindowID() == a, "workspace 1 remembers its focused window")
        #expect(h.frame(a) == left && h.frame(b) == right && h.isParked(c))
    }

    @Test("switching to the shown workspace or an empty one")
    func emptyAndSame() {
        let (h, a, b, _) = threeWindows()
        h.fake.clearFrameWrites()
        #expect(h.run("workspace 1") == .success())
        #expect(h.fake.frameWrites.isEmpty)
        #expect(h.run("workspace 5") == .success())
        h.settle()
        #expect(h.reconciler.workspace.name == "5")
        #expect(h.isParked(a) && h.isParked(b))
        #expect(h.handler.debugState().workspaces.map(\.name) == ["1", "2", "5"])
    }

    @Test("new windows open on the current workspace")
    func newWindow() {
        let (h, _, _, c) = threeWindows()
        _ = h.run("workspace 2")
        h.settle()
        let d = h.fake.openWindow(app: .terminal)
        h.settle()
        #expect(h.notation("2") == "h[\(c.rawValue) \(d.rawValue)]")
        #expect(h.frame(d) == right)
    }

    @Test("a window closed while hidden leaves its workspace")
    func closeWhileHidden() {
        let (h, a, b, c) = threeWindows()
        h.fake.closeWindow(c)
        h.settle()
        #expect(h.notation("2") == "h[]")
        #expect(h.reconciler.workspaceOf(c) == nil)
        #expect(h.frame(a) == left && h.frame(b) == right)
        #expect(h.run("workspace 2") == .success())
        h.settle()
        #expect(h.isParked(a) && h.isParked(b))
    }

    @Test("focusing a hidden window (Dock, app switcher) shows its workspace")
    func focusFollows() {
        let (h, a, b, c) = threeWindows()
        h.fake.userFocus(c)
        h.settle()
        #expect(h.reconciler.workspace.name == "2")
        #expect(h.frame(c) == screen && h.isParked(a) && h.isParked(b))
    }

    @Test("a hidden window the app moves back on screen is parked again")
    func reparks() {
        let (h, _, _, c) = threeWindows()
        h.fake.userSetFrame(Rect(x: 100, y: 100, width: 500, height: 400), of: c)
        h.settle()
        #expect(h.isParked(c))
        #expect(h.reconciler.workspace.name == "1")
    }

    @Test("moving to the same workspace or with nothing focused does nothing")
    func moveNodeEdges() {
        let (h, a, b, _) = threeWindows()
        h.fake.clearFrameWrites()
        #expect(h.run("move-node-to-workspace 1") == .success())
        #expect(h.fake.frameWrites.isEmpty)
        h.fake.closeWindow(a)
        h.fake.closeWindow(b)
        h.settle()
        #expect(h.run("move-node-to-workspace 3").error == "no tiled window has focus")
    }

    @Test("while paused, workspace commands refuse")
    func paused() {
        let (h, _, _, _) = threeWindows()
        h.reconciler.pause()
        #expect(h.run("workspace 2").error?.contains("not managing") == true)
        #expect(h.reconciler.workspace.name == "1")
    }

    @Test("a rescue brings every parked window back, as on quit, panic or a crash")
    func rescue() {
        let (h, a, b, c) = threeWindows()
        _ = h.run("workspace 3")
        h.settle()
        h.reconciler.pause()
        let result = WindowRescue.run(h.fake, including: { _ in true })
        #expect(Set(result.moved.keys) == [a, b, c])
        let screens = h.fake.visibleFrames()
        #expect(
            [a, b, c].allSatisfy { h.frame($0).map { WindowRescue.isReachable($0, on: screens) } == true })
    }

    @Test(
        "a parked window is unreachable on every display layout",
        arguments: [
            [Rect(x: 0, y: 25, width: 1440, height: 875)],
            // a second display to the right, taller, lower, smaller; one above; one to the left
            [Rect(x: 0, y: 25, width: 1440, height: 875), Rect(x: 1440, y: -200, width: 2560, height: 1415)],
            [Rect(x: 0, y: 25, width: 1440, height: 875), Rect(x: 1440, y: 500, width: 800, height: 600)],
            [Rect(x: 0, y: 25, width: 1440, height: 875), Rect(x: 200, y: -1080, width: 1920, height: 1080)],
            [Rect(x: 0, y: 25, width: 1440, height: 875), Rect(x: -1920, y: 0, width: 1920, height: 1200)],
            [
                Rect(x: 0, y: 25, width: 1440, height: 875), Rect(x: 1440, y: 0, width: 1920, height: 1080),
                Rect(x: -1080, y: -400, width: 1080, height: 1920),
            ],
        ])
    func parkedIsUnreachable(screens: [Rect]) {
        for size in [
            Size(width: 50, height: 30), Size(width: 800, height: 600), Size(width: 5000, height: 3000),
        ] {
            let parked = Parking.frame(for: size, on: screens)
            #expect(!WindowRescue.isReachable(parked, on: screens), "\(size) on \(screens)")
            #expect(Parking.isParked(parked, on: screens))
        }
    }

    @Test("parked windows stay off other displays: right of the main one, at its bottom-left corner")
    func parkingAvoidsOtherDisplays() {
        let main = Rect(x: 0, y: 28, width: 1496, height: 856)
        let right = Rect(x: 1496, y: -113, width: 1920, height: 1055)
        let left = Rect(x: -1920, y: 0, width: 1920, height: 1080)
        let size = Size(width: 800, height: 600)

        let alone = Parking.frame(for: size, on: [main])
        #expect(alone.origin == Point(x: 1495, y: 883))

        let withRight = Parking.frame(for: size, on: [main, right])
        #expect(withRight.origin == Point(x: -799, y: 883))
        #expect(!withRight.intersects(right))

        let withLeft = Parking.frame(for: size, on: [main, left])
        #expect(withLeft.origin == Point(x: 1495, y: 883))

        // Displays on both sides: no corner of the main one is free, so the next display's.
        let both = Parking.frame(for: size, on: [main, right, left])
        #expect(both.origin == Point(x: 3415, y: 941))
        #expect(![main, left].contains { both.intersects($0) })
        #expect(!WindowRescue.isReachable(both, on: [main, right, left]))
    }
}
