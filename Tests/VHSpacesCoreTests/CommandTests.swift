import Testing
import VHSpacesCore
import VHSpacesTestSupport

/// One value of every command shape.
private let displayTargets: [DisplayTarget] =
    Direction.allCases.map(DisplayTarget.direction) + [.next, .prev]
private let displayCommands: [Command] =
    displayTargets.map { Command.moveWorkspaceToMonitor($0, wrapAround: false) }
    + displayTargets.map { Command.focusMonitor($0, wrapAround: true) }

let everyCommand: [Command] =
    Direction.allCases.map(Command.focus) + Direction.allCases.map(Command.move)
    + Command.defaultWorkspaces.map(Command.workspace)
    + Command.defaultWorkspaces.map(Command.moveNodeToWorkspace)
    + Command.defaultWorkspaces.map(Command.summonWorkspace)
    + displayCommands
    + [
        .layout([.set(.horizontal)]), .layout([.set(.vertical)]), .layout([.toggle]), .layout([.accordion]),
        .layout([.tiles]), .layout([.tiles, .set(.horizontal), .set(.vertical)]),
        .layout([.floating, .tiling]), .joinWith(.left), .joinWith(.down), .flattenWorkspaceTree,
        .closeAllWindowsButCurrent, .mode("main"), .mode("service"),
        .execAndForget("open -a Mail"), .moveMouse(.monitorLazyCenter), .moveMouse(.windowLazyCenter),
        .workspaceStep(next: true, wrapAround: false), .workspaceStep(next: false, wrapAround: true),
        .moveNodeToWorkspaceStep(next: true, name: nil, follow: false, wrapAround: true),
        .moveNodeToWorkspaceStep(next: nil, name: "S", follow: true, wrapAround: false),
        .moveNodeToMonitor(.next, wrapAround: true, follow: true),
        .moveNodeToMonitor(.direction(.left), wrapAround: false, follow: false),
        .swap(.left), .close(quitIfLastWindow: false), .close(quitIfLastWindow: true), .focusBackAndForth,
        .fullscreen(nil, noOuterGaps: false), .fullscreen(true, noOuterGaps: true),
        .fullscreen(false, noOuterGaps: false),
        .nativeFullscreen(nil), .nativeFullscreen(true), .nativeFullscreen(false),
        .queryWindows(.all, QueryOutput()), .queryWindows(.focused, QueryOutput(json: true)),
        .queryWindows(.workspace("visible"), QueryOutput(format: "%{window-id}|%{app-name}")),
        .listWorkspaces(WorkspaceQuery()),
        .listWorkspaces(WorkspaceQuery(focused: true, empty: false, output: QueryOutput(json: true))),
        .listWorkspaces(
            WorkspaceQuery(monitor: .number(2), visible: true, output: QueryOutput(format: "%{workspace}"))),
        .listWorkspaces(WorkspaceQuery(monitor: .focused)),
        .listMonitors(focused: false, QueryOutput()), .listMonitors(focused: true, QueryOutput(json: true)),
        .focusWithin(.left, boundaries: .workspace, action: .wrapAroundTheWorkspace),
        .focusWithin(.down, boundaries: .allMonitorsOuterFrame, action: .fail),
        .workspace("S"), .workspaceBackAndForth, .moveNodeToWorkspace("mail-2"), .summonWorkspace("Пошта"),
        .resize(.width, 50), .resize(.height, -30), .balance, .toggleFloating,
        .runCallback(forEveryWindow: true), .runCallback(forEveryWindow: false),
        .reloadConfig, .enable, .disable, .restoreWindows, .debugState, .listWindows, .ping,
        .subscribe(Set(SubscriptionEvent.allCases)), .subscribe([.focusChanged, .workspaceChanged]),
    ]

@Suite("Command parsing")
struct CommandTests {
    @Test("every command survives a round trip through its text", arguments: everyCommand)
    func roundTrip(command: Command) throws {
        #expect(try Command.parse(command.description) == command)
        #expect(try Command.parse(words: command.words) == command)
        let request = IPCRequest(command)
        #expect(try Command.parse(words: [request.command] + request.args) == command, "as the CLI sends it")
    }

    @Test("every spec belongs to a command and every command to a spec")
    func specsMatchCommands() {
        #expect(Set(everyCommand.map(\.name)) == Set(CommandSpec.all.map(\.name)))
        #expect(Set(CommandSpec.all.map(\.name)).count == CommandSpec.all.count, "duplicate names")
        for command in everyCommand {
            let spec = command.spec.arguments
            let arguments = command.arguments.filter { !command.spec.flags.contains($0) }
            if spec.last?.isVariadic == true {
                #expect(arguments.count >= spec.count, "\(command)")
            } else {
                #expect(spec.count == arguments.count, "\(command)")
            }
            for (index, value) in arguments.enumerated() {
                let argument = spec[min(index, spec.count - 1)]
                #expect(argument.accepts(value), "\(command)")
            }
        }
    }

    @Test("focus options take a value, in any order, before or after the direction")
    func focusOptions() throws {
        #expect(
            try Command.parse("focus --boundaries workspace left")
                == .focusWithin(.left, boundaries: .workspace, action: .stop))
        #expect(
            try Command.parse("focus right --boundaries-action wrap-around-all-monitors")
                == .focusWithin(.right, boundaries: .allMonitorsOuterFrame, action: .wrapAroundAllMonitors))
        #expect(throws: CommandError.self) { try Command.parse("focus --boundaries left") }
        #expect(throws: CommandError.self) { try Command.parse("focus left --boundaries") }
        #expect(
            CommandSpec.named("focus")?.usage.contains("[--boundaries workspace|all-monitors-outer-frame]")
                == true)
    }

    @Test("extra spaces and tabs are fine")
    func whitespace() throws {
        #expect(try Command.parse("  focus \t left ") == .focus(.left))
    }

    @Test(
        "mistakes get a helpful message",
        arguments: [
            ("", "no command given; run `vhspaces --help` for the list"),
            ("focsu left", "unknown command 'focsu'; did you mean 'focus'?"),
            ("debug", "unknown command 'debug'; did you mean 'debug-state'?"),
            ("Ping", "unknown command 'Ping'; did you mean 'ping'?"),
            ("xyzzy", "unknown command 'xyzzy'; run `vhspaces --help` for the list"),
            (
                "focus",
                "focus takes 1 argument, got 0; usage: focus [--boundaries workspace|all-monitors-outer-frame] [--boundaries-action stop|fail|wrap-around-the-workspace|wrap-around-all-monitors] <left|right|up|down>"
            ),
            (
                "focus left right",
                "focus takes 1 argument, got 2; usage: focus [--boundaries workspace|all-monitors-outer-frame] [--boundaries-action stop|fail|wrap-around-the-workspace|wrap-around-all-monitors] <left|right|up|down>"
            ),
            ("ping now", "ping takes no arguments, got 1; usage: ping"),
            ("focus west", "focus: 'west' is not a valid direction; use left, right, up or down"),
            (
                "workspace a/b",
                "workspace: 'a/b' is not a valid workspace; use a name of up to 16 letters, digits, - or _, such as 1 or S"
            ),
            (
                "workspace abcdefghijklmnopq",
                "workspace: 'abcdefghijklmnopq' is not a valid workspace; use a name of up to 16 letters, digits, - or _, such as 1 or S"
            ),
            (
                "layout",
                "layout takes at least 1 argument, got 0; usage: layout <h|v|horizontal|vertical|toggle|accordion|tiles|floating|tiling>..."
            ),
            (
                "layout tiles sideways",
                "layout: 'sideways' is not a valid layout; use h, v, horizontal, vertical, toggle, accordion, tiles, floating or tiling"
            ),
            (
                "layout stacked",
                "layout: 'stacked' is not a valid layout; use h, v, horizontal, vertical, toggle, accordion, tiles, floating or tiling"
            ),
            (
                "resize depth +5",
                "resize: 'depth' is not a valid dimension; use width, height, smart or smart-opposite"
            ),
            (
                "resize width 0",
                "resize: '0' is not a valid amount; use a number of points such as +50 or -50"
            ),
            (
                "resize width",
                "resize takes 2 arguments, got 1; usage: resize <width|height|smart|smart-opposite> <+N|-N>"
            ),
        ])
    func errors(line: String, message: String) {
        #expect(throws: (any Error).self) { try Command.parse(line) }
        do {
            _ = try Command.parse(line)
        } catch {
            #expect(error.description == message)
        }
    }
}

@MainActor
@Suite("Command execution")
struct CommandExecutionTests {
    private func setUp() -> (FakeWindowSystem, CommandHandler, [WindowID]) {
        let fake = FakeWindowSystem(screen: Rect(x: 0, y: 25, width: 1200, height: 800))
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let handler = CommandHandler(
            reconciler: reconciler, settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let ids = (0..<2).map { _ in fake.openWindow(app: .terminal) }
        reconciler.start()
        fake.userFocus(ids[1])
        fake.deliverEvents()
        reconciler.reconcileIfNeeded()
        return (fake, handler, ids)
    }

    @Test("layout v stacks the windows, layout toggle puts them side by side again")
    func layout() {
        let (fake, handler, ids) = setUp()
        #expect(handler.handle(IPCRequest(command: "layout", args: ["v"])) == .success())
        #expect(handler.reconciler.workspace.notation == "v[\(ids[0].rawValue) \(ids[1].rawValue)]")
        #expect(
            fake.windows().first { $0.id == ids[0] }?.frame == Rect(x: 0, y: 25, width: 1200, height: 400))
        #expect(handler.handle(IPCRequest(command: "layout", args: ["toggle"])).ok)
        #expect(handler.reconciler.workspace.notation.hasPrefix("h["))
        #expect(fake.windows().first { $0.id == ids[0] }?.frame == Rect(x: 0, y: 25, width: 600, height: 800))
    }

    @Test("layout needs a tiled window with focus and VHSpaces managing")
    func layoutRefused() {
        let (fake, handler, _) = setUp()
        handler.reconciler.pause()
        #expect(
            handler.handle(IPCRequest(command: "layout", args: ["v"])).error?.contains("not managing") == true
        )
        _ = handler.reconciler.resume()
        let empty = CommandHandler(
            reconciler: Reconciler(system: FakeWindowSystem(), workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        #expect(empty.handle(IPCRequest(command: "layout", args: ["v"])).error == "no tiled window has focus")
        _ = fake
    }

    @Test("focus and move act on the focused window")
    func focusAndMove() {
        let (fake, handler, ids) = setUp()
        #expect(fake.focusedWindowID() == ids[1])
        #expect(handler.handle(IPCRequest(command: "focus", args: ["left"])) == .success())
        #expect(fake.focusedWindowID() == ids[0])
        #expect(handler.handle(IPCRequest(command: "focus", args: ["left"])) == .success())
        #expect(fake.focusedWindowID() == ids[0], "the edge: nothing happens")
        #expect(handler.handle(IPCRequest(command: "move", args: ["right"])) == .success())
        #expect(handler.reconciler.workspace.windowIDs == [ids[1], ids[0]])
        #expect(
            fake.windows().first { $0.id == ids[0] }?.frame == Rect(x: 600, y: 25, width: 600, height: 800))
    }

    @Test("every command works: none is planned any more")
    func nothingPlanned() {
        #expect(CommandSpec.all.allSatisfy { $0.plannedIn == nil })
    }

    @Test("parse errors come back as failures")
    func parseErrors() {
        let (_, handler, _) = setUp()
        #expect(
            handler.handle(IPCRequest(command: "focus", args: ["west"])).error
                == "focus: 'west' is not a valid direction; use left, right, up or down")
    }
}
