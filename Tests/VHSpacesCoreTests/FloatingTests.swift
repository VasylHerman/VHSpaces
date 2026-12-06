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
    let a: WindowID
    let b: WindowID

    /// Two tiled windows, `b` focused.
    init() {
        reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        handler = CommandHandler(
            reconciler: reconciler, settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        a = fake.openWindow(app: .terminal)
        b = fake.openWindow(app: .safari)
        reconciler.start()
        settle()
    }

    func settle() {
        for _ in 1...10 {
            fake.deliverEvents()
            guard reconciler.reconcileIfNeeded() != nil else { return }
        }
        Issue.record("reconcile loop did not settle")
    }

    func run(_ line: String) -> IPCResponse {
        let words = line.split(separator: " ").map(String.init)
        let response = handler.handle(IPCRequest(command: words[0], args: Array(words.dropFirst())))
        settle()
        return response
    }

    func frame(_ id: WindowID) -> Rect? { fake.windows().first { $0.id == id }?.frame }
}

@MainActor
@Suite("Floating windows")
struct FloatingTests {
    @Test("toggle-floating takes the window out of the tree, keeping its frame; twice puts it back")
    func toggleTwice() {
        let h = Harness()
        #expect(h.run("toggle-floating").result == .string("floating"))
        #expect(h.reconciler.workspace.notation == "h[\(h.a.rawValue)]")
        #expect(h.reconciler.workspace.floating == [h.b])
        #expect(h.frame(h.a) == screen)
        #expect(h.frame(h.b) == right, "keeps the frame it had")
        let state = h.handler.debugState()
        #expect(state.windows.first { $0.id == h.b }?.floating == true)
        #expect(state.windows.first { $0.id == h.b }?.managed == true)
        #expect(state.workspaces.first?.floating == [h.b])

        #expect(h.run("toggle-floating").result == .string("tiled"))
        #expect(h.reconciler.workspace.notation == "h[\(h.a.rawValue) \(h.b.rawValue)]")
        #expect(h.reconciler.workspace.floating.isEmpty)
        #expect(h.frame(h.a) == left && h.frame(h.b) == right)
    }

    @Test("a reconcile never moves a floating window, wherever the user puts it")
    func neverMoved() {
        let h = Harness()
        _ = h.run("toggle-floating")
        let placed = Rect(x: 300, y: 200, width: 400, height: 300)
        h.fake.userSetFrame(placed, of: h.b)
        h.settle()
        h.fake.clearFrameWrites()
        _ = h.fake.openWindow(app: .terminal)  // a new window re-tiles the others
        h.settle()
        #expect(h.frame(h.b) == placed)
        #expect(!h.fake.frameWrites.contains { $0.window == h.b })
        #expect(h.reconciler.workspaceOf(h.fake.windows().last?.id ?? h.a)?.floating == [h.b])
    }

    @Test("a floating window is hidden and shown with its workspace, back where it was")
    func hiddenWithWorkspace() {
        let h = Harness()
        _ = h.run("toggle-floating")
        let placed = Rect(x: 300, y: 200, width: 400, height: 300)
        h.fake.userSetFrame(placed, of: h.b)
        h.settle()
        _ = h.run("workspace 2")
        #expect(h.frame(h.b).map { Parking.isParked($0, on: h.fake.visibleFrames()) } == true)
        _ = h.run("workspace 1")
        #expect(h.frame(h.b) == placed)
    }

    @Test("a floating window comes back even if macOS did not park it exactly where asked")
    func clampedParking() {
        let h = Harness()
        h.fake.lowestTop = screen.maxY - 40
        _ = h.run("toggle-floating")
        let placed = Rect(x: 300, y: 200, width: 400, height: 300)
        h.fake.userSetFrame(placed, of: h.b)
        h.settle()
        _ = h.run("workspace 2")
        let parked = h.frame(h.b) ?? .zero
        #expect(parked.minY == screen.maxY - 40, "clamped")
        #expect(Parking.isParked(parked, on: h.fake.visibleFrames()))
        _ = h.run("workspace 1")
        #expect(h.frame(h.b) == placed)
        #expect(h.frame(h.a) == screen)
    }

    @Test("move-node-to-workspace takes a floating window along, still floating")
    func moveFloating() {
        let h = Harness()
        _ = h.run("toggle-floating")
        #expect(h.run("move-node-to-workspace 3") == .success())
        #expect(h.reconciler.workspace(named: "3")?.floating == [h.b])
        #expect(h.reconciler.workspace.floating.isEmpty)
        #expect(h.fake.focusedWindowID() == h.a)
        _ = h.run("workspace 3")
        #expect(h.frame(h.b) == right)
        #expect(h.handler.debugState().workspaces.map(\.name) == ["1", "3"])
    }

    @Test("move and layout refuse on a floating window; focus goes back to the tiled windows")
    func commandsOnFloating() {
        let h = Harness()
        _ = h.run("toggle-floating")
        #expect(h.run("move left").error?.contains("floats") == true)
        #expect(h.run("layout v").error?.contains("floats") == true)
        #expect(h.run("focus up") == .success(), "any direction goes back to the tiled windows")
        #expect(h.fake.focusedWindowID() == h.a)
    }

    @Test("a floating window that closes leaves its workspace; a rescue brings parked ones back")
    func closeAndRescue() {
        let h = Harness()
        _ = h.run("toggle-floating")
        _ = h.run("workspace 2")
        let result = WindowRescue.run(h.fake, including: { _ in true })
        #expect(result.moved.keys.contains(h.b))
        h.fake.closeWindow(h.b)
        h.settle()
        #expect(h.reconciler.workspaceOf(h.b) == nil)
    }
}
