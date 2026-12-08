import Testing
import VHSpacesTestSupport

@testable import VHSpacesCore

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

@MainActor
@Suite("Windows sized in steps")
struct SizeStepTests {
    @Test("windows that round up to a step take the step below and fit side by side")
    func fitSideBySide() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"), gaps: .none)
        let windows = (0..<2).map { _ in fake.openWindow(app: .textEdit) }
        for id in windows { fake.setSizeStep(Size(width: 7, height: 7), of: id) }
        reconciler.start()
        settle(fake, reconciler)
        // 600 rounds up to 602; asking for 598 gives 595.
        let rects = frames(fake, windows).compactMap { $0 }
        #expect(rects.map(\.width) == [595, 595])
        #expect(rects.allSatisfy { $0.minX >= screen.minX && $0.maxX <= screen.maxX })
        #expect(rects[0].maxX <= rects[1].minX)
        #expect(reconciler.minimumSizes.isEmpty)
        fake.clearFrameWrites()
        settle(fake, reconciler)
        #expect(fake.frameWrites.isEmpty)

        // Once their step is known, a new layout takes one write each, on the grid.
        let third = fake.openWindow(app: .textEdit)
        fake.clearFrameWrites()
        settle(fake, reconciler)
        let stepped = fake.frameWrites.filter { windows.contains($0.window) }
        #expect(stepped.count == 2)
        #expect(stepped.allSatisfy { $0.requested.width == 399 && $0.actual.width == 399 })
        let all = frames(fake, windows + [third]).compactMap { $0 }
        for (left, right) in zip(all, all.dropFirst()) { #expect(left.maxX <= right.minX) }
    }

    @Test("stepped windows in an accordion that fills the display settle")
    func accordion() {
        // The test Mac: a 1728 × 1001 display, gaps of 3, an accordion of twelve windows, four of
        // them a terminal's, which rounds to the nearest of 6 + 7n × 7 + 14n.
        let display = Rect(x: 0, y: 33, width: 1728, height: 1001)
        let fake = FakeWindowSystem(screen: display)
        let reconciler = Reconciler(
            system: fake, workspace: Workspace(name: "1"),
            gaps: Gaps(inner: 3, outer: 3))
        reconciler.newWorkspaceAccordion = true
        let windows = (0..<12).map { _ in fake.openWindow(app: .textEdit) }
        for id in windows[4..<8] {
            fake.setSizeStep(Size(width: 7, height: 14), base: Size(width: 6, height: 7), of: id)
        }
        reconciler.start()
        var reconciles = 0
        for _ in 0..<30 {
            fake.deliverEvents()
            if reconciler.reconcileIfNeeded() != nil { reconciles += 1 }
        }
        let before = reconciles
        fake.clearFrameWrites()
        for _ in 0..<10 {
            fake.deliverEvents()
            if reconciler.reconcileIfNeeded() != nil { reconciles += 1 }
        }
        #expect(fake.frameWrites.isEmpty, "settled: \(fake.frameWrites.prefix(4))")
        #expect(reconciles == before)
    }

    @Test("a window that goes back to its own size after every write is left at it")
    func snapsBack() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"), gaps: .none)
        let windows = (0..<2).map { _ in fake.openWindow(app: .textEdit) }
        fake.setSettlesAt(Size(width: 590, height: 806), of: windows[1])
        reconciler.start()
        for _ in 0..<20 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
        fake.clearFrameWrites()
        let count = reconciler.reconcileCount
        for _ in 0..<10 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
        #expect(fake.frameWrites.isEmpty, "no more fighting: \(fake.frameWrites.prefix(3))")
        #expect(reconciler.reconcileCount == count)
        #expect(frames(fake, windows)[1]?.size == Size(width: 590, height: 806))
        #expect(frames(fake, windows)[0]?.width == 600, "the other window keeps its place")
    }

    @Test("a window that goes back to a size bigger than its tile gets room, like a minimum size")
    func snapsBackBigger() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"), gaps: .none)
        let windows = (0..<2).map { _ in fake.openWindow(app: .textEdit) }
        fake.setSettlesAt(Size(width: 700, height: 800), of: windows[1])
        reconciler.start()
        for _ in 0..<20 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
        fake.clearFrameWrites()
        for _ in 0..<10 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
        #expect(fake.frameWrites.isEmpty, "no more fighting: \(fake.frameWrites.prefix(3))")
        let rects = frames(fake, windows).compactMap { $0 }
        #expect(rects[1].width == 700)
        #expect(rects[0].maxX <= rects[1].minX, "no overlap: \(rects)")
        #expect(rects.allSatisfy { $0.minX >= screen.minX && $0.maxX <= screen.maxX })
    }

    @Test("the grid gives the largest size on it that fits")
    func grid() {
        let grid = SizeGrid(bigger: Size(width: 867, height: 987), smaller: Size(width: 860, height: 987))
        #expect(grid.step == Size(width: 7, height: 0))
        #expect(grid.fitting(Size(width: 864, height: 991)) == Size(width: 860, height: 991))
        #expect(grid.fitting(Size(width: 1728, height: 500)) == Size(width: 1728, height: 500))
        #expect(grid.fitting(Size(width: 576, height: 500)) == Size(width: 573, height: 500))
        let both = SizeGrid(
            bigger: Size(width: 860, height: 1004), smaller: Size(width: 860, height: 987), old: grid)
        #expect(both.step == Size(width: 7, height: 17))
    }

    @Test("a real minimum is still learned after asking for less")
    func minimumStillLearned() {
        let (fake, reconciler, windows) = threeWindows()
        fake.setMinimumSize(Size(width: 500, height: 100), of: windows[1])
        fake.openWindow(app: .textEdit)
        settle(fake, reconciler)
        #expect(reconciler.minimumSizes[windows[1]]?.width == 500)
    }

    @Test("the probe asks for less by the overshoot, only along the axes that overshot")
    func probe() {
        let target = Rect(x: 0, y: 0, width: 864, height: 991)
        #expect(Reconciler.probe(for: target, after: target) == nil)
        #expect(
            Reconciler.probe(for: target, after: Rect(x: 0, y: 0, width: 867, height: 987))
                == Rect(x: 0, y: 0, width: 861, height: 991))
    }
}

@MainActor
@Suite("Fixed-size windows")
struct FixedSizeTests {
    @Test("a window that never changes size is moved once and then left alone")
    func movedOnce() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"), gaps: .none)
        let calculator = fake.openWindow(app: .textEdit, frame: Rect(x: 700, y: 300, width: 230, height: 400))
        fake.setFixedSize(of: calculator)
        _ = fake.openWindow(app: .textEdit)
        reconciler.start()
        settle(fake, reconciler)
        let writes = fake.frameWrites.filter { $0.window == calculator }
        #expect(writes.count == 1)
        #expect(writes.first.map { $0.actual.size == Size(width: 230, height: 400) } == true)
        #expect(fake.windows().first { $0.id == calculator }?.frame.origin == Point(x: 0, y: 25))

        // Later reconciles do not try the size again, and report no failure.
        let result = reconciler.reconcile()
        #expect(result.failures.isEmpty)
        #expect(fake.frameWrites.filter { $0.window == calculator }.count == 1)
    }
}
