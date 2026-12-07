import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let area = Rect(x: 0, y: 0, width: 1000, height: 600)

private func id(_ number: UInt32) -> WindowID { WindowID(number) }

@Suite("Accordion")
struct AccordionTests {
    @Test("an accordion stacks its windows, each shifted by one step")
    func layout() throws {
        let workspace = try Workspace.make("h[1 2 3]")
        workspace.setAccordion(true, around: id(2))
        #expect(workspace.notation == "ah[1 2 3]")
        let frames = workspace.layout(in: area, gaps: Gaps(inner: 10, outer: 0))
        #expect(frames[id(1)] == Rect(x: 0, y: 0, width: 940, height: 600))
        #expect(frames[id(2)] == Rect(x: 30, y: 0, width: 940, height: 600))
        #expect(frames[id(3)] == Rect(x: 60, y: 0, width: 940, height: 600))
        #expect(workspace.invariantViolations().isEmpty)
    }

    @Test("accordion-padding sets the step; 0 puts the windows exactly on top of each other")
    func padding() throws {
        let workspace = try Workspace.make("h[1 2 3]")
        workspace.setAccordion(true, around: id(2))
        let frames = workspace.layout(in: area, accordionPadding: 15)
        #expect(frames[id(1)] == Rect(x: 0, y: 0, width: 970, height: 600))
        #expect(frames[id(3)] == Rect(x: 30, y: 0, width: 970, height: 600))
        let none = workspace.layout(in: area, accordionPadding: 0)
        #expect(none[id(1)] == area && none[id(3)] == area)
    }

    @Test("a vertical accordion shifts down; a nested one keeps its place in the tiles")
    func nested() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        workspace.setAccordion(true, around: id(3))
        #expect(workspace.notation == "h[1 av[2 3]]")
        let frames = workspace.layout(in: area)
        #expect(frames[id(1)] == Rect(x: 0, y: 0, width: 500, height: 600))
        #expect(frames[id(2)] == Rect(x: 500, y: 0, width: 500, height: 570))
        #expect(frames[id(3)] == Rect(x: 500, y: 30, width: 500, height: 570))
    }

    @Test("many windows in a small area: the step shrinks so every window stays usable")
    func smallArea() throws {
        let workspace = try Workspace.make("h[1 2 3 4 5 6 7 8 9 10]")
        workspace.setAccordion(true, around: id(1))
        let frames = workspace.layout(in: Rect(x: 0, y: 0, width: 400, height: 300))
        #expect(frames[id(1)]?.width == 220)  // step 20: 400 - 9 * 20
        #expect(frames[id(10)]?.maxX == 400)
    }

    @Test("tiles turns an accordion back; toggle, h and v only change its direction")
    func back() throws {
        let workspace = try Workspace.make("h[1 2]")
        workspace.setAccordion(true, around: id(1))
        workspace.toggleOrientation(around: id(1))
        #expect(workspace.notation == "av[1 2]")
        workspace.setAccordion(false, around: id(1))
        #expect(workspace.notation == "v[1 2]")
        workspace.setAccordion(true, around: id(1))
        workspace.setOrientation(.horizontal, around: id(1))
        #expect(workspace.notation == "ah[1 2]")
    }

    @Test("layout with several values takes the first one the container does not have")
    func cycle() throws {
        let workspace = try Workspace.make("h[1 2]")
        let slash: [LayoutChange] = [.tiles, .set(.horizontal), .set(.vertical)]
        let comma: [LayoutChange] = [.accordion, .set(.horizontal), .set(.vertical)]
        workspace.changeLayout(slash, around: id(1))
        #expect(workspace.notation == "v[1 2]")
        workspace.changeLayout(slash, around: id(1))
        #expect(workspace.notation == "h[1 2]")
        workspace.changeLayout(comma, around: id(1))
        #expect(workspace.notation == "ah[1 2]")
        workspace.changeLayout(comma, around: id(1))
        #expect(workspace.notation == "av[1 2]")
        workspace.changeLayout(comma, around: id(1))
        #expect(workspace.notation == "ah[1 2]")
        workspace.changeLayout(slash, around: id(1))
        #expect(workspace.notation == "h[1 2]")
        // One value it already has: nothing changes; toggle always applies.
        workspace.changeLayout([.tiles], around: id(1))
        #expect(workspace.notation == "h[1 2]")
        workspace.changeLayout([.toggle], around: id(1))
        #expect(workspace.notation == "v[1 2]")
    }

    @Test("an accordion inside tiles of the same orientation is not merged into them")
    func noMerge() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        workspace.setAccordion(true, around: id(2))
        workspace.toggleOrientation(around: id(2))
        #expect(workspace.notation == "h[1 ah[2 3]]")
        #expect(workspace.invariantViolations().isEmpty)
        workspace.remove(id(3))
        #expect(workspace.notation == "h[1 2]")
    }

    @Test("focus steps through the accordion in order, then leaves it by geometry")
    func focusOrder() throws {
        let workspace = try Workspace.make("h[1 v[2 3 4]]")
        workspace.setAccordion(true, around: id(3))
        #expect(workspace.accordionNeighbour(of: id(2), .down) == id(3))
        #expect(workspace.accordionNeighbour(of: id(3), .down) == id(4))
        #expect(workspace.accordionNeighbour(of: id(4), .down) == nil)
        #expect(workspace.accordionNeighbour(of: id(3), .up) == id(2))
        #expect(workspace.accordionNeighbour(of: id(3), .left) == nil)
        let frames = workspace.layout(in: area)
        #expect(Navigation.neighbour(of: id(3), .left, in: frames) == id(1))
    }

    @Test("resize skips the accordion and resizes the container around it")
    func resize() throws {
        let workspace = try Workspace.make("h[1 v[2 3]]")
        workspace.setAccordion(true, around: id(2))
        workspace.toggleOrientation(around: id(2))  // h[1 ah[2 3]]
        #expect(workspace.resize(id(2), .width, by: 100, frames: workspace.layout(in: area)))
        let frames = workspace.layout(in: area)
        #expect(frames[id(1)]?.width == 400)
        #expect(frames[id(2)].map { $0.minX == 400 && $0.width == 570 } == true)
    }
}

@MainActor
@Suite("Accordion commands")
struct AccordionCommandTests {
    @Test("layout accordion, focus through it, layout tiles")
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

        #expect(handler.execute(try Command.parse("layout accordion")).ok)
        #expect(handler.reconciler.workspace.notation == "ah[\(a.rawValue) \(b.rawValue)]")
        let width = { (window: WindowID) in fake.windows().first { $0.id == window }?.frame }
        #expect(width(a) == Rect(x: 0, y: 25, width: 1170, height: 800))
        #expect(width(b) == Rect(x: 30, y: 25, width: 1170, height: 800))
        #expect(handler.debugState().workspaces.first?.tree.accordion == true)

        #expect(handler.execute(.focus(.right)).ok)
        #expect(fake.focusedWindowID() == b)
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        #expect(handler.execute(.focus(.left)).ok)
        #expect(fake.focusedWindowID() == a)

        #expect(handler.execute(.layout([.tiles])).ok)
        #expect(width(b) == Rect(x: 600, y: 25, width: 600, height: 800))
    }
}
