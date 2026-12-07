import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1440, height: 875)
private let right = Rect(x: 1440, y: -100, width: 1920, height: 1055)

@MainActor
private func twoDisplays(pins: [String: [DisplayPattern]]) -> (FakeWindowSystem, CommandHandler) {
    let fake = FakeWindowSystem(screen: main)
    fake.otherScreens = [right]
    fake.screenNames = ["Built-in Retina Display", "DELL U2720Q"]
    let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
    reconciler.pins = pins
    let handler = CommandHandler(
        reconciler: reconciler, settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    fake.openWindow(app: .terminal)
    reconciler.start()
    return (fake, handler)
}

@MainActor
@Suite("Pinned workspaces")
struct PinnedWorkspaceTests {
    @Test("a pinned workspace shows on its display, found by role, number or name")
    func shownOnItsDisplay() {
        let (_, handler) = twoDisplays(pins: [
            "3": [.secondary], "4": [.name("dell")], "5": [.number(2)], "6": [.number(3), .main],
        ])
        let reconciler = handler.reconciler
        func shown() -> [String] { reconciler.displays.map(\.workspace) }
        // At start the current workspace stays on the main display; the other one shows the
        // first workspace pinned to it.
        #expect(shown() == ["1", "3"])
        for name in ["4", "5", "3"] {
            #expect(handler.execute(.workspace(WorkspaceName(stringLiteral: name))).ok)
            #expect(shown() == ["1", name] && reconciler.workspace.name == name)
        }
        // No third display: the next pattern, the main one.
        #expect(handler.execute(.workspace(6)).ok)
        #expect(shown() == ["6", "3"])
    }

    @Test("summon and move-workspace-to-monitor leave a pinned workspace on its display")
    func staysPut() {
        let (_, handler) = twoDisplays(pins: ["3": [.secondary]])
        let reconciler = handler.reconciler
        #expect(handler.execute(.summonWorkspace(3)).ok)
        #expect(reconciler.displays.map(\.workspace) == ["1", "3"] && reconciler.workspace.name == "3")
        #expect(handler.execute(.moveWorkspaceToMonitor(.direction(.left), wrapAround: false)).ok)
        #expect(reconciler.displays.map(\.workspace) == ["1", "3"])
    }

    @Test("at start a pinned workspace takes its display; a pin to a missing display does nothing")
    func atStart() {
        let (_, handler) = twoDisplays(pins: ["1": [.secondary], "2": [.name("LG")]])
        let reconciler = handler.reconciler
        #expect(reconciler.displays.map(\.workspace) == ["2", "1"])
        #expect(reconciler.workspace.name == "1")
    }

    @Test("while its display is unplugged, a pinned workspace behaves like any other")
    func unplugged() {
        let (fake, handler) = twoDisplays(pins: ["3": [.secondary]])
        let reconciler = handler.reconciler
        fake.changeScreens(main: main, others: [])
        fake.deliverEvents()
        reconciler.reconcileIfNeeded()
        #expect(handler.execute(.workspace(3)).ok)
        #expect(reconciler.displays.map(\.workspace) == ["3"])
        fake.changeScreens(main: main, others: [right])
        fake.deliverEvents()
        reconciler.reconcileIfNeeded()
        #expect(handler.execute(.workspace(1)).ok)
        #expect(handler.execute(.workspace(3)).ok)
        #expect(reconciler.displays.last?.workspace == "3")
    }

    @Test("the config pins workspaces by role, number, name or a list of them")
    func config() throws {
        let config = try Config.parse(
            """
            [workspace-to-monitor-force-assignment]
            1 = 'main'
            C = 'secondary'
            S = 2
            M = ['DELL', 'main']
            """)
        #expect(
            config.pins == [
                "1": [.main], "C": [.secondary], "S": [.number(2)], "M": [.name("DELL"), .main],
            ])
        #expect(config.ignored.isEmpty)
        #expect(throws: ConfigError.self) {
            try Config.parse("[workspace-to-monitor-force-assignment]\nS = 0")
        }
    }
}

@MainActor
@Suite("Gaps per display")
struct GapsPerDisplayTests {
    @Test("each display lays out with its own gaps, the first matching override per side")
    func perDisplay() throws {
        let fake = FakeWindowSystem(screen: main)
        fake.otherScreens = [right]
        fake.screenNames = ["Built-in Retina Display", "DELL U2720Q"]
        let reconciler = Reconciler(
            system: fake, workspace: Workspace(name: "1"), gaps: Gaps(inner: 0, outer: 10))
        reconciler.gapOverrides = [
            GapOverride(.top, on: .main, 30), GapOverride(.left, on: .name("dell"), 50),
            GapOverride(.left, on: .secondary, 99),
        ]
        let a = fake.openWindow(app: .terminal, frame: Rect(x: 100, y: 100, width: 400, height: 300))
        let b = fake.openWindow(app: .textEdit, frame: Rect(x: 1600, y: 100, width: 400, height: 300))
        reconciler.start()
        #expect(
            reconciler.gaps(onDisplay: 0)
                == Gaps(horizontal: 0, vertical: 0, left: 10, right: 10, top: 30, bottom: 10))
        #expect(reconciler.gaps(onDisplay: 1).left == 50 && reconciler.gaps(onDisplay: 1).top == 10)
        let frame = { (id: WindowID) in fake.windows().first { $0.id == id }?.frame }
        #expect(frame(a) == Rect(x: 10, y: 55, width: 1420, height: 835))
        #expect(frame(b)?.minX == 1490)
    }
}
