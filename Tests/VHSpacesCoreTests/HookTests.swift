import Testing
import VHSpacesCore
import VHSpacesTestSupport

@MainActor
private final class FakeRunner: ProgramRunner {
    struct Run: Equatable {
        var arguments: [String]
        var environment: [String: String]
        var timeout: Duration?
    }
    var runs: [Run] = []
    func run(_ arguments: [String], environment: [String: String], timeout: Duration?) {
        runs.append(Run(arguments: arguments, environment: environment, timeout: timeout))
    }
}

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
private func setUp() -> (FakeWindowSystem, CommandHandler, FakeRunner, [WindowID]) {
    let fake = FakeWindowSystem(screen: screen)
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let runner = FakeRunner()
    handler.runner = runner
    let windows = (0..<2).map { _ in fake.openWindow(app: .textEdit) }
    handler.reconciler.start()
    fake.deliverEvents()
    handler.reconciler.reconcileIfNeeded()
    return (fake, handler, runner, windows)
}

@Suite("Running programs")
struct ExecCommandTests {
    @Test("exec-and-forget keeps the rest of the line as it is")
    func parse() throws {
        #expect(
            try Command.parse("exec-and-forget  sketchybar --trigger 'a  b'")
                == .execAndForget("sketchybar --trigger 'a  b'"))
        #expect(try Command.parse("move-mouse window-lazy-center") == .moveMouse(.windowLazyCenter))
        #expect(throws: CommandError.self) { try Command.parse("exec-and-forget") }
    }

    @Test("the config reads the hooks; commands VHSpaces cannot run are listed")
    func config() throws {
        let config = try Config.parse(
            """
            after-startup-command = ['exec-and-forget sketchybar', 'teleport']
            exec-on-workspace-change = ['/bin/bash', '-c', 'sketchybar --trigger workspace_change']
            on-focus-changed = ['move-mouse window-lazy-center']
            """)
        #expect(config.startupCommands == [.execAndForget("sketchybar")])
        #expect(
            config.workspaceChangeProgram == ["/bin/bash", "-c", "sketchybar --trigger workspace_change"])
        #expect(config.focusChangeCommands == [.moveMouse(.windowLazyCenter)])
        #expect(
            config.ignored.count == 1
                && config.ignored[0].hasPrefix("line 1: after-startup-command: teleport"))
    }
}

@MainActor
@Suite("Hooks")
struct HookTests {
    @Test("exec-and-forget runs the line with bash and does not wait")
    func execAndForget() {
        let (_, handler, runner, _) = setUp()
        #expect(handler.execute(.execAndForget("open -a Mail")).ok)
        #expect(
            runner.runs == [
                .init(arguments: ["/bin/bash", "-c", "open -a Mail"], environment: [:], timeout: nil)
            ])
    }

    @Test("exec-on-workspace-change runs once per change with both workspaces, stopped if it hangs")
    func workspaceChange() {
        let (_, handler, runner, _) = setUp()
        handler.setHooks(workspaceChange: ["/usr/bin/true"], focusChange: [])
        #expect(handler.execute(.workspace(2)).ok)
        #expect(handler.execute(.workspace(3)).ok)
        #expect(runner.runs.isEmpty, "hooks wait for runHooks, never run inside a command")
        handler.runHooks()
        #expect(
            runner.runs.map(\.environment) == [
                ["VHSPACES_FOCUSED_WORKSPACE": "2", "VHSPACES_PREV_WORKSPACE": "1"],
                ["VHSPACES_FOCUSED_WORKSPACE": "3", "VHSPACES_PREV_WORKSPACE": "2"],
            ])
        #expect(
            runner.runs.allSatisfy {
                $0.arguments == ["/usr/bin/true"] && $0.timeout == CommandHandler.hookTimeout
            })
        handler.runHooks()
        #expect(runner.runs.count == 2, "each change runs once")
    }

    @Test("on-focus-changed runs its commands once for a burst of focus changes")
    func focusChange() {
        let (fake, handler, _, windows) = setUp()
        handler.setHooks(workspaceChange: [], focusChange: [.moveMouse(.windowLazyCenter)])
        fake.mouse = Point(x: 5000, y: 5000)
        fake.userFocus(windows[0])
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        fake.userFocus(windows[1])
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        handler.runHooks()
        let frame = fake.windows().first { $0.id == windows[1] }?.frame
        #expect(fake.mouseMoves == [frame?.center].compactMap { $0 })
    }

    @Test("without hooks nothing is collected")
    func off() {
        let (_, handler, runner, _) = setUp()
        #expect(handler.execute(.workspace(2)).ok)
        handler.setHooks(workspaceChange: ["/usr/bin/true"], focusChange: [])
        handler.runHooks()
        #expect(runner.runs.isEmpty)
    }

    @Test("after-startup-command runs its commands")
    func startup() {
        let (_, handler, runner, _) = setUp()
        handler.runStartupCommands([.execAndForget("sketchybar")])
        #expect(runner.runs.map(\.arguments) == [["/bin/bash", "-c", "sketchybar"]])
    }
}
