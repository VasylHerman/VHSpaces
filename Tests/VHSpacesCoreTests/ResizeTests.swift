import Foundation
import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let area = Rect(x: 0, y: 0, width: 1000, height: 600)

private func id(_ number: UInt32) -> WindowID { WindowID(number) }

/// Within the rounding of whole-point frames.
private func close(_ value: Double?, _ expected: Double) -> Bool {
    value.map { abs($0 - expected) <= 2 } ?? false
}

/// Resize window `number` by `delta` and return the new frames.
@discardableResult
private func resize(
    _ workspace: Workspace, _ number: UInt32, _ dimension: ResizeDimension, _ delta: Double,
    gaps: Gaps = .none
) -> (changed: Bool, frames: [WindowID: Rect]) {
    let changed = workspace.resize(
        id(number), dimension, by: delta, frames: workspace.layout(in: area, gaps: gaps))
    return (changed, workspace.layout(in: area, gaps: gaps))
}

@Suite("Resize and balance")
struct ResizeTests {
    @Test("growing a window takes the space from its sibling")
    func growWidth() throws {
        let workspace = try Workspace.make("h[1 2]")
        let (changed, frames) = resize(workspace, 1, .width, 100)
        #expect(changed)
        #expect(frames[id(1)] == Rect(x: 0, y: 0, width: 600, height: 600))
        #expect(frames[id(2)] == Rect(x: 600, y: 0, width: 400, height: 600))
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test("smart resizes along the container's direction, smart-opposite across it")
    func smart() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        #expect(workspace.resolved(.smart, around: id(1)) == .width)
        #expect(workspace.resolved(.smart, around: id(2)) == .height)
        #expect(workspace.resolved(.smartOpposite, around: id(2)) == .width)
        #expect(workspace.resolved(.height, around: id(2)) == .height)
        let wider = resize(workspace, 1, .smart, 100).frames
        #expect(wider[id(1)]?.width == 600)
        let taller = resize(workspace, 2, .smart, 100).frames
        #expect(taller[id(2)]?.height == 400)
        let across = resize(workspace, 2, .smartOpposite, -100).frames
        #expect(across[id(2)]?.width == 300)
    }

    @Test("in an accordion, smart follows the accordion's direction")
    func smartAccordion() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        workspace.setAccordion(true, around: id(2))
        #expect(workspace.notation == "h[1 av[2 3]]")
        #expect(workspace.resolved(.smart, around: id(2)) == .height)
        // Nothing splits the height above the accordion: nothing changes.
        #expect(!resize(workspace, 2, .smart, 100).changed)
        #expect(resize(workspace, 2, .smartOpposite, 100).changed)
    }

    @Test("the space comes from the siblings in proportion to their sizes")
    func proportional() throws {
        let workspace = try Workspace.make("h[1 2 3]")
        resize(workspace, 1, .width, -100)  // 233 | 383 | 384
        let frames = resize(workspace, 2, .width, 100).frames
        let widths = [1, 2, 3].compactMap { frames[id($0)]?.width }
        #expect(widths.reduce(0, +) == 1000)
        #expect(abs(widths[1] - 484) <= 2)
        // 1 and 3 shrink by the same ratio
        #expect(abs(widths[0] / widths[2] - 233.0 / 384.0) < 0.01)
    }

    @Test("height in a side-by-side container resizes the nearest stacked container")
    func ancestor() throws {
        let workspace = try Workspace.make("v[h[1 2] 3]")
        let frames = resize(workspace, 1, .height, 100).frames
        #expect(frames[id(1)]?.height == 400)
        #expect(frames[id(2)]?.height == 400)
        #expect(frames[id(3)] == Rect(x: 0, y: 400, width: 1000, height: 200))
    }

    @Test("nothing to resize when no container splits that dimension")
    func nothing() throws {
        #expect(!resize(try Workspace.make("h[1 2]"), 1, .height, 50).changed)
        #expect(!resize(try Workspace.make("h[1]"), 1, .width, 50).changed)
    }

    @Test("a window never gets smaller than 5% of its container, nor pushes others below it")
    func limits() throws {
        let workspace = try Workspace.make("h[1 2]")
        var frames = resize(workspace, 1, .width, -5000).frames
        #expect(frames[id(1)]?.width == 50)
        #expect(!resize(workspace, 1, .width, -10).changed)
        frames = resize(workspace, 1, .width, 5000).frames
        #expect(frames[id(2)]?.width == 50)
    }

    @Test("gaps are not counted as window space")
    func gaps() throws {
        let workspace = try Workspace.make("h[1 2]")
        let gaps = Gaps(inner: 20, outer: 10)
        let frames = resize(workspace, 1, .width, 50, gaps: gaps).frames
        // 980 wide inside the outer gaps, 960 after the inner one: 480 | 480 → 530 | 430
        #expect(frames[id(1)]?.width == 530)
        #expect(frames[id(2)]?.width == 430)
        #expect(frames[id(2)]?.maxX == 990)
    }

    @Test("a new window gets an equal share, the others keep their proportions")
    func insertAfterResize() throws {
        let workspace = try Workspace.make("h[1 2]")
        resize(workspace, 1, .width, 100)  // 600 | 400
        workspace.insert(id(3), after: id(2))
        let frames = workspace.layout(in: area)
        // 1 and 2 keep 3:2 between them; rounding leaves a point or two either way
        #expect(close(frames[id(3)]?.width, 333))
        #expect(close(frames[id(1)]?.width, 400))
        #expect(close(frames[id(2)]?.width, 267))
    }

    @Test("closing a window gives its space to the others in proportion")
    func removeAfterResize() throws {
        let workspace = try Workspace.make("h[1 2 3]")
        resize(workspace, 1, .width, 167)  // 500 | 250 | 250
        workspace.remove(id(3))
        let frames = workspace.layout(in: area)
        #expect(close(frames[id(1)]?.width, 667))
        #expect(close(frames[id(2)]?.width, 333))
    }

    @Test("a container that dissolves keeps its share for the window left in it")
    func dissolveKeepsShare() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        resize(workspace, 2, .width, 200)  // the v container: 300 | 700
        workspace.remove(id(3))
        #expect(workspace.notation == "h[1 2]")
        #expect(workspace.layout(in: area)[id(2)]?.width == 700)
    }

    @Test("a container merging into its parent shares out its own share")
    func mergeKeepsShare() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        resize(workspace, 2, .width, 200)  // 300 | 700
        workspace.setOrientation(.horizontal, around: id(2))
        #expect(workspace.notation == "h[1 2 3]")
        let frames = workspace.layout(in: area)
        #expect(frames[id(1)]?.width == 300)
        #expect(frames[id(2)]?.width == 350)
        #expect(frames[id(3)]?.width == 350)
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test("balance makes every window equal again")
    func balance() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        resize(workspace, 2, .height, 100)
        resize(workspace, 1, .width, -200)
        #expect(workspace.balance())
        #expect(workspace.layout(in: area) == (try Workspace.make("h[1 v[2 3]]").layout(in: area)))
        #expect(!workspace.balance())
    }
}

@MainActor
@Suite("Resize commands")
struct ResizeCommandTests {
    @Test("resize and balance change the frames of the focused window and debug-state shows weights")
    func commands() throws {
        let screen = Rect(x: 0, y: 25, width: 1200, height: 800)
        let fake = FakeWindowSystem(screen: screen)
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .terminal)
        handler.reconciler.start()
        fake.userFocus(a)
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        let width = { (window: WindowID) in fake.windows().first { $0.id == window }?.frame.width }

        #expect(handler.execute(try Command.parse("resize width +100")).ok)
        #expect(width(a) == 700)
        #expect(width(b) == 500)
        let tree = try #require(handler.debugState().workspaces.first?.tree)
        #expect(
            tree.children?.map(\.weight)
                == [700.0 / 600.0, 500.0 / 600.0].map {
                    ($0 * 1000).rounded() / 1000
                })

        #expect(handler.execute(.balance).ok)
        #expect(width(a) == 600)
        #expect(handler.debugState().workspaces.first?.tree.children?.first?.weight == nil)
    }
}
