import Foundation
import Testing
import VHSpacesCore
import VHSpacesTestSupport

@Suite("Config")
struct ConfigTests {
    @Test("without a file: the defaults; a file replaces them")
    func defaults() throws {
        #expect(Config.defaults.gaps == Gaps(inner: 8, outer: 8))
        #expect(Config.defaults.bindings == Keybinding.defaults)
        #expect(Config.defaults.workspaces == (1...9).map(String.init))
        let empty = try Config.parse("# nothing\n")
        #expect(empty.bindings.isEmpty)
        #expect(empty.workspaces.isEmpty)
        #expect(empty.gaps == Gaps.none)
        #expect(empty.ignored.isEmpty)
    }

    @Test("a config in the common format, as people use it every day")
    func everyday() throws {
        let config = try Config.parse(
            """
            # Comments everywhere
            config-version = 2
            after-startup-command = ['exec-and-forget open -a Mail']
            start-at-login = true
            enable-normalization-flatten-containers = true
            accordion-padding = 15
            persistent-workspaces = ["1", "2", "A",
                                     "S"]

            [key-mapping]
                preset = 'qwerty'

            [gaps]
                inner.horizontal = 3
                inner.vertical =   4
                outer.left =       5
                outer.bottom =     6
                outer.top =        [{ monitor.main = 16 }, 24]
                outer.right =      7

            [mode.main.binding]
                alt-slash = 'layout tiles horizontal vertical'
                alt-h = 'focus left'
                alt-shift-h = "move left"
                alt-minus = 'resize smart -50'
                alt-1 = 'workspace 1'
                alt-shift-s = 'move-node-to-workspace S'
                alt-tab = 'workspace-back-and-forth'
                alt-shift-tab = 'move-workspace-to-monitor --wrap-around next'
                alt-shift-semicolon = 'mode service'
                alt-r = ['reload-config', 'balance']

            [mode.service.binding]
                esc = ['reload-config', 'mode main']
                r = ['flatten-workspace-tree', 'mode main']

            [[on-window-detected]]
            if.app-id = 'com.googlecode.iterm2'
            run = "move-node-to-workspace I"

            [[on-window-detected]]
            if.app-id = 'com.apple.systempreferences'
            run = ['layout floating']

            [[on-window-detected]]
            if.app-name-regex-substring = 'chat'
            run = 'move-node-to-workspace C'
            """)
        #expect(config.workspaces == ["1", "2", "A", "S"])
        #expect(config.startAtLogin == true)
        #expect(config.accordionPadding == 15)
        #expect(config.gaps == Gaps(horizontal: 3, vertical: 4, left: 5, right: 7, top: 24, bottom: 6))
        #expect(config.gapOverrides == [GapOverride(.top, on: .main, 16)])
        let bindings = Dictionary(
            uniqueKeysWithValues: config.bindings.map { ($0.keys.description, $0.command) })
        #expect(bindings["alt-slash"] == .layout([.tiles, .set(.horizontal), .set(.vertical)]))
        #expect(bindings["alt-h"] == .focus(.left))
        #expect(bindings["alt-shift-h"] == .move(.left))
        #expect(bindings["alt-1"] == .workspace(1))
        #expect(bindings["alt-shift-s"] == .moveNodeToWorkspace("S"))
        #expect(bindings["alt-tab"] == .workspaceBackAndForth)
        #expect(bindings["alt-shift-tab"] == .moveWorkspaceToMonitor(.next, wrapAround: true))
        #expect(bindings["alt-minus"] == .resize(.smart, -50))
        #expect(bindings["alt-shift-semicolon"] == .mode("service"))
        #expect(
            config.bindings.first { $0.keys.description == "alt-r" }?.commands == [.reloadConfig, .balance])
        #expect(config.bindings.count == 10, "only these keys; the defaults are gone")
        // Keys without modifiers work in other modes.
        #expect(
            config.modes["service"]?.map(\.keys.description) == ["esc", "r"])
        #expect(
            config.modes["service"]?.first?.commands == [.reloadConfig, .mode("main")])
        #expect(config.modes["service"]?.last?.commands == [.flattenWorkspaceTree, .mode("main")])
        #expect(
            config.rules == [
                WindowRule(app: "com.googlecode.iterm2", workspace: "I"),
                WindowRule(app: "com.apple.systempreferences", float: true),
                WindowRule(appName: "chat", workspace: "C"),
            ])
        // Read and left alone, each with its line; never an error. Settings that match what
        // VHSpaces does anyway (normalization on) are not listed.
        #expect(
            config.ignored == [
                "line 3: after-startup-command"
            ])
    }

    @Test("only binding modes other than main take keys without modifiers")
    func modifiers() throws {
        let config = try Config.parse("[mode.main.binding]\nr = 'balance'\n[mode.x.binding]\nr = 'balance'")
        #expect(config.bindings.isEmpty)
        #expect(config.modes["x"]?.map(\.keys) == [KeyCombo([], "r")])
        #expect(config.ignored.first?.hasPrefix("line 2: r: 'r' needs a modifier") == true)
    }

    @Test("gaps per display: role, number or name pattern, then the default")
    func gapsPerDisplay() throws {
        let config = try Config.parse(
            """
            [gaps]
            outer.top = [{ monitor.main = 16 }, { monitor.'DELL' = 8 }, { monitor.2 = 4 }, 24]
            inner.horizontal = [{ monitor.secondary = 2 }]
            """)
        #expect(config.gaps.top == 24 && config.gaps.innerHorizontal == 0)
        #expect(
            config.gapOverrides == [
                GapOverride(.top, on: .main, 16), GapOverride(.top, on: .name("DELL"), 8),
                GapOverride(.top, on: .number(2), 4), GapOverride(.innerHorizontal, on: .secondary, 2),
            ])
        #expect(throws: ConfigError.self) { try Config.parse("[gaps]\nouter.top = [{ monitor.main = 300 }]") }
        #expect(throws: ConfigError.self) { try Config.parse("[gaps]\nouter.top = ['x']") }
    }

    @Test("on-focused-monitor-changed: the mouse pointer follows focus, or not")
    func mouseFollowsFocus() throws {
        #expect(try Config.parse("").mouseFollowsFocus == false)
        let on = try Config.parse("on-focused-monitor-changed = ['move-mouse monitor-lazy-center']")
        #expect(on.mouseFollowsFocus && on.ignored.isEmpty)
        let off = try Config.parse("on-focused-monitor-changed = []")
        #expect(!off.mouseFollowsFocus && off.ignored.isEmpty)
        let other = try Config.parse("on-focused-monitor-changed = ['move-mouse window-lazy-center']")
        #expect(!other.mouseFollowsFocus)
        #expect(
            other.ignored == [
                "line 1: on-focused-monitor-changed: only ['move-mouse monitor-lazy-center'] is supported"
            ])
    }

    @Test("config-version 1: the workspaces the keys name always exist")
    func versionOne() throws {
        let config = try Config.parse(
            """
            [mode.main.binding]
            alt-s = 'workspace S'
            alt-shift-s = 'move-node-to-workspace s'
            alt-1 = 'workspace 1'
            """)
        #expect(config.workspaces == ["S", "1"])
        let two = try Config.parse("config-version = 2\n[mode.main.binding]\nalt-s = 'workspace S'")
        #expect(two.workspaces.isEmpty)
    }

    @Test(
        "real mistakes are explained with the line",
        arguments: [
            ("[gaps]\nouter.left = 500", 2, "must be from 0 to 200, not 500"),
            ("config-version = 3", 1, "must be from 1 to 2"),
            ("start-at-login = 1", 1, "`start-at-login` must be true or false"),
            ("persistent-workspaces = [\"1\", \"S\", \"s\"]", 1, "lists \"S\" twice (names ignore case)"),
            ("persistent-workspaces = [\"a b\"]", 1, "\"a b\" is not a workspace name"),
            ("[[on-window-detected]]\nif.app-id = 1", 2, "must be text in quotes"),
            ("a = 1 2", 1, "unexpected"),
        ])
    func errors(text: String, line: Int, message: String) {
        #expect {
            _ = try Config.parse(text)
        } throws: { error in
            guard let error = error as? ConfigError else { return false }
            return error.line == line && error.message.contains(message)
        }
    }

    @Test("keys that cannot work are listed, not errors")
    func skippedKeys() throws {
        let config = try Config.parse(
            """
            [mode.main.binding]
            ctrl-alt-cmd-esc = 'focus left'
            hyper-h = 'focus left'
            alt-q = 'focsu left'
            alt-w = 1
            """)
        #expect(config.bindings.isEmpty)
        #expect(config.ignored.count == 4)
        #expect(config.ignored[0].contains("panic key"))
        #expect(config.ignored[1].contains("unknown modifier 'hyper'"))
        #expect(config.ignored[2].contains("unknown command 'focsu'"))
        #expect(config.ignored[3].contains("text in quotes"))
    }

    @Test("the example in the docs parses")
    func example() throws {
        let config = try Config.parse(ConfigOption.example)
        #expect(config.rules.count == 2)
        #expect(config.workspaces == ["1", "2", "3", "S"])
        #expect(config.rules.last?.workspace == "S")
        #expect(config.ignored.isEmpty)
    }

    @Test("every toml example in the Configuration guide parses", arguments: ["", "uk/"])
    func guideExamples(language: String) throws {
        let url = GeneratedDocsTests.root.appendingPathComponent(
            "docs/src/content/docs/\(language)guides/configuration.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        let blocks = text.components(separatedBy: "```toml\n").dropFirst().map {
            $0.components(separatedBy: "```").first ?? ""
        }
        #expect(blocks.count >= 3)
        for block in blocks {
            let config = try Config.parse(block)
            #expect(config.ignored.isEmpty, "\(block)")
        }
    }
}

@MainActor
@Suite("Config rules")
struct RuleTests {
    private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

    @Test("conditions: app name and window title patterns, the workspace; all must hold")
    func conditions() throws {
        let config = try Config.parse(
            #"""
            [[on-window-detected]]
            if.app-name-regex-substring = 'text'
            if.window-title-regex-substring = '^notes\b'
            run = 'move-node-to-workspace N'
            [[on-window-detected]]
            if.workspace = 's'
            run = 'layout floating'
            """#)
        #expect(config.ignored.isEmpty)
        let app = AppInfo(pid: 9, bundleID: "com.apple.TextEdit", name: "TextEdit")
        let notes = WindowInfo(id: WindowID(1), app: app, title: "Notes 2026", frame: .zero)
        #expect(config.rule(for: notes, on: "1")?.workspace == "N")
        var other = notes
        other.title = "My notes"
        #expect(config.rule(for: other, on: "1") == nil, "the title must match too")
        #expect(config.rule(for: other, on: "S")?.float == true, "workspace names ignore case")
    }

    @Test("check-further-callbacks lets later rules apply; otherwise the first rule wins")
    func checkFurther() throws {
        let config = try Config.parse(
            """
            [[on-window-detected]]
            if.app-id = 'com.apple.TextEdit'
            check-further-callbacks = true
            run = 'layout floating'
            [[on-window-detected]]
            if.app-name-regex-substring = 'edit'
            run = 'move-node-to-workspace E'
            [[on-window-detected]]
            if.app-id = 'com.apple.TextEdit'
            run = 'move-node-to-workspace X'
            """)
        let app = AppInfo(pid: 9, bundleID: "com.apple.TextEdit", name: "TextEdit")
        let rule = config.rule(for: WindowInfo(id: WindowID(1), app: app, frame: .zero), on: "1")
        #expect(rule?.float == true && rule?.workspace == "E")
    }

    @Test("a broken pattern is an error on its line; unknown conditions skip the rule")
    func badConditions() throws {
        #expect(throws: ConfigError.self) {
            try Config.parse(
                "[[on-window-detected]]\nif.app-name-regex-substring = '(('\nrun = 'layout floating'")
        }
        let config = try Config.parse(
            "[[on-window-detected]]\nif.app-id = 'a'\nif.during-startup = true\nrun = 'layout floating'")
        #expect(config.rules.isEmpty && config.ignored.count == 1)
    }

    @Test("a rule assigns a new window of that app to its workspace, or floats it")
    func rules() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let config = try? Config.parse(
            """
            [[on-window-detected]]
            if.app-id = "com.apple.Safari"
            run = "move-node-to-workspace 3"
            [[on-window-detected]]
            if.app-id = "com.apple.Terminal"
            run = "layout floating"
            """)
        reconciler.rule = { config?.rule(for: $0, on: $1) }
        let a = fake.openWindow(app: .terminal, frame: Rect(x: 50, y: 60, width: 300, height: 200))
        let b = fake.openWindow(app: .safari)
        let c = fake.openWindow(app: AppInfo(pid: 9, bundleID: "com.apple.TextEdit", name: "TextEdit"))
        reconciler.start()
        #expect(reconciler.workspace.notation == "h[\(c.rawValue)]")
        #expect(reconciler.workspace.floating == [a])
        #expect(reconciler.workspace(named: "3")?.notation == "h[\(b.rawValue)]")
        #expect(reconciler.workspace.name == "1", "like i3, the workspace on screen stays")
        let frame = { (id: WindowID) in fake.windows().first { $0.id == id }?.frame ?? .zero }
        #expect(frame(a) == Rect(x: 50, y: 60, width: 300, height: 200), "floating: not moved")
        #expect(Parking.isParked(frame(b), on: fake.visibleFrames()))
        #expect(frame(c) == screen)
        reconciler.show("3")
        #expect(frame(b) == screen)
    }

    @Test("run-callback applies the rules again: to the focused window, or to every window")
    func runCallback() throws {
        let fake = FakeWindowSystem(screen: screen)
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let reconciler = handler.reconciler
        let config = try Config.parse(
            """
            [[on-window-detected]]
            if.app-id = "com.apple.Safari"
            run = "move-node-to-workspace 3"
            [[on-window-detected]]
            if.app-id = "com.apple.Terminal"
            run = "layout floating"
            """)
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .safari)
        let c = fake.openWindow(app: .textEdit)
        reconciler.start()
        // Windows that were there before the rules: nothing applied yet.
        reconciler.rule = { config.rule(for: $0, on: $1) }
        reconciler.move(c, toWorkspace: "2")
        fake.userFocus(b)
        #expect(handler.execute(.runCallback(forEveryWindow: false)).ok)
        #expect(reconciler.workspaceOf(b)?.name == "3")
        #expect(!reconciler.isFloating(a), "only the focused window")
        #expect(handler.execute(.runCallback(forEveryWindow: true)).ok)
        #expect(reconciler.isFloating(a))
        #expect(reconciler.workspaceOf(c)?.name == "2", "no rule: stays")
        #expect(reconciler.applyRules() == 0, "nothing left to do")
        #expect(
            try Command.parse("run-callback --for-every-window on-window-detected")
                == .runCallback(forEveryWindow: true))
        #expect(throws: CommandError.self) { try Command.parse("run-callback on-focus-changed") }
    }

    @Test("a window VHSpaces stops managing while parked is brought back on screen")
    func unmanagedWhileParked() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .safari)
        reconciler.start()
        reconciler.move(b, toWorkspace: "2")
        let frame = { (id: WindowID) in fake.windows().first { $0.id == id }?.frame ?? .zero }
        #expect(Parking.isParked(frame(b), on: fake.visibleFrames()))
        reconciler.shouldManage = { $0.app.bundleID != AppInfo.safari.bundleID }  // like a new allowlist
        reconciler.reconcile()
        #expect(reconciler.workspaceOf(b) == nil)
        #expect(WindowRescue.isReachable(frame(b), on: fake.visibleFrames()))
        #expect(frame(a) == screen)
    }
}
