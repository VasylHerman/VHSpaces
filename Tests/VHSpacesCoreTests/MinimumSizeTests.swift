import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
private func threeWindows() -> (FakeWindowSystem, Reconciler, [WindowID]) {
    let fake = FakeWindowSystem(screen: screen)
    let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"), gaps: .none)
    let windows = (0..<3).map { _ in fake.openWindow(app: .textEdit) }
    reconciler.start()
    settle(fake, reconciler)
    return (fake, reconciler, windows)
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ reconciler: Reconciler) {
    for _ in 0..<10 {
        fake.deliverEvents()
        reconciler.reconcileIfNeeded()
    }
}

@MainActor
private func frames(_ fake: FakeWindowSystem, _ windows: [WindowID]) -> [Rect?] {
    windows.map { id in fake.windows().first { $0.id == id }?.frame }
}

@Suite("Minimum sizes in the layout")
struct MinimumLayoutTests {
    @Test("a window gets its minimum along the container, the others share the rest by weight")
    func layout() throws {
        let workspace = try Workspace.make("h[1 2 v[3 4]]")
        let area = Rect(x: 0, y: 0, width: 1200, height: 800)
        let frames = workspace.layout(in: area, minimums: [WindowID(2): Size(width: 500, height: 900)])
        #expect(frames[WindowID(1)] == Rect(x: 0, y: 0, width: 350, height: 800))
        #expect(frames[WindowID(2)] == Rect(x: 350, y: 0, width: 500, height: 800))
        #expect(frames[WindowID(3)] == Rect(x: 850, y: 0, width: 350, height: 400))
        // A nested window's minimum counts for its container.
        let nested = workspace.layout(in: area, minimums: [WindowID(4): Size(width: 600, height: 0)])
        #expect(nested[WindowID(3)]?.width == 600 && nested[WindowID(1)]?.width == 300)
    }

    @Test("minimums that do not fit leave the layout as it was")
    func tooBig() throws {
        let workspace = try Workspace.make("h[1 2 3]")
        let area = Rect(x: 0, y: 0, width: 1200, height: 800)
        let minimums = [WindowID(1): Size(width: 700, height: 0), WindowID(2): Size(width: 700, height: 0)]
        #expect(workspace.layout(in: area, minimums: minimums) == workspace.layout(in: area))
    }
}

@MainActor
@Suite("Minimum sizes")
struct MinimumSizeTests {
    @Test("a window that refuses to get narrower makes the others give way")
    func othersMakeRoom() {
        let (fake, reconciler, windows) = threeWindows()
        fake.setMinimumSize(Size(width: 500, height: 100), of: windows[1])
        fake.openWindow(app: .textEdit)  // four windows: 300 each, too narrow for it
        settle(fake, reconciler)
        let all = reconciler.workspace.windowIDs
        #expect(reconciler.minimumSizes[windows[1]]?.width == 500)
        let widths = frames(fake, all).map { $0?.width }
        #expect(widths == [233, 500, 233, 234])
        // Neighbours never overlap.
        let rects = frames(fake, all).compactMap { $0 }
        for (left, right) in zip(rects, rects.dropFirst()) { #expect(left.maxX <= right.minX) }
    }

    @Test("when the minimums cannot fit, the windows overlap as before, without a loop")
    func noLoop() {
        let (fake, reconciler, windows) = threeWindows()
        for id in windows { fake.setMinimumSize(Size(width: 500, height: 100), of: id) }
        fake.openWindow(app: .textEdit)
        settle(fake, reconciler)
        fake.clearFrameWrites()
        settle(fake, reconciler)
        #expect(fake.frameWrites.isEmpty)
    }
}
