import Foundation
import Testing
import VHSpacesCore
import VHSpacesTestSupport

@Suite("Config")
struct ConfigTests {
    @Test("an empty file is the defaults")
    func empty() throws {
        #expect(try Config.parse("") == Config.defaults)
        #expect(try Config.parse("# nothing\n") == Config.defaults)
        #expect(Config.defaults.gaps == Gaps(inner: 8, outer: 8))
        #expect(Config.defaults.bindings == Keybinding.defaults)
    }

    @Test("every setting")
    func settings() throws {
        let config = try Config.parse(
            """
            allow = ["com.apple.TextEdit"]
            dry-run = true

            [gaps]
            inner = 0
            outer = 20

            [bindings]
            alt-enter = "layout toggle"
            alt-slash = ""
            alt-h = "focus right"

            [[rule]]
            app = "com.apple.Music"
            workspace = 9

            [[rule]]
            app = "com.apple.systempreferences"
            float = true
            """)
        #expect(config.allow == ["com.apple.TextEdit"])
        #expect(config.dryRun)
        #expect(config.gaps == Gaps(inner: 0, outer: 20))
        let bindings = Dictionary(
            uniqueKeysWithValues: config.bindings.map { ($0.keys.description, $0.command) })
        #expect(bindings["alt-enter"] == .layout([.toggle]))
        #expect(bindings["alt-slash"] == nil, "turned off")
        #expect(bindings["alt-h"] == .focus(.right))
        #expect(bindings["alt-l"] == .focus(.right), "the other defaults stay")
        #expect(config.bindings.count == Keybinding.defaults.count)
        #expect(
            config.rules == [
                WindowRule(app: "com.apple.Music", workspace: "9"),
                WindowRule(app: "com.apple.systempreferences", float: true),
            ])
        let music = WindowInfo(
            id: WindowID(1), app: AppInfo(pid: 1, bundleID: "com.apple.Music", name: "Music"), title: "",
            frame: .zero)
        #expect(config.rule(for: music)?.workspace == "9")
    }

    @Test(
        "mistakes are explained with the line",
        arguments: [
            ("gapz.inner = 1", 1, "unknown setting `gapz.inner`; did you mean `gaps.inner`?"),
            ("[gaps]\ninner = \"8\"", 2, "`gaps.inner` must be a number from 0 to 200, not a string"),
            ("[gaps]\nouter = 500", 2, "must be from 0 to 200, not 500"),
            ("dry-run = 1", 1, "`dry-run` must be true or false"),
            ("allow = \"com.apple.TextEdit\"", 1, "`allow` must be a list of text"),
            ("[bindings]\nalt-q = \"focsu left\"", 2, "alt-q: unknown command 'focsu'"),
            ("[bindings]\nhyper-h = \"focus left\"", 2, "unknown modifier 'hyper'"),
            ("[bindings]\nctrl-alt-cmd-escape = \"focus left\"", 2, "panic key"),
            (
                "[bindings]\nalt-shift-h = \"\"\nshift-alt-h = \"move left\"", 3,
                "bound twice (first on line 2)"
            ),
            ("[bindings]\nalt-h = 1", 2, "must be text in quotes"),
            ("[[rule]]\nfloat = true", 1, "[[rule]] needs `app`"),
            ("[[rule]]\napp = \"a\"\nworkspace = \"a b\"", 3, "\"a b\" is not a workspace name"),
            ("[[rule]]\napp = \"a\"\nworkspace = true", 3, "must be a workspace name"),
            ("workspaces = [\"1\", \"S\", \"s\"]", 1, "lists \"S\" twice (names ignore case)"),
            ("workspaces = []", 1, "must be a list of workspace names"),
            ("[[rule]]\napp = \"a\"\nfloating = true", 3, "did you mean `float`?"),
            ("[[rules]]\napp = \"a\"", 1, "did you mean `[[rule]]`?"),
            ("[keys]\n", 1, "unknown setting `[keys]`"),
            ("gaps = 8", 1, "`gaps` is a table"),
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

    @Test("the example in the docs parses")
    func example() throws {
        let config = try Config.parse(ConfigOption.example)
        #expect(config.rules.count == 3)
        #expect(config.workspaces == ["1", "2", "3", "S"])
        #expect(config.rules.last?.workspace == "S")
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
            #expect(throws: Never.self, "\(block)") { _ = try Config.parse(block) }
        }
    }
}

@MainActor
@Suite("Config rules")
struct RuleTests {
    private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

    @Test("a rule assigns a new window of that app to its workspace, or floats it")
    func rules() {
        let fake = FakeWindowSystem(screen: screen)
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let config = try? Config.parse(
            """
            [[rule]]
            app = "com.apple.Safari"
            workspace = 3
            [[rule]]
            app = "com.apple.Terminal"
            float = true
            """)
        reconciler.rule = { config?.rule(for: $0) }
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
