import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1200, height: 800)
private let left = Rect(x: -1000, y: 25, width: 1000, height: 800)

/// Workspace 1 on the main display with a TextEdit and a Safari window, workspace 2 on the
/// display to its left with a Terminal window; Safari has focus.
@MainActor
private func setUp() throws -> (FakeWindowSystem, CommandHandler, [WindowID]) {
    let fake = FakeWindowSystem(screen: main)
    fake.otherScreens = [left]
    fake.screenNames = ["Built-in Display", "LG HDR 4K"]
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let text = fake.openWindow(app: .textEdit, title: "Notes")
    let safari = fake.openWindow(app: .safari, title: "Start Page")
    handler.reconciler.start()
    settle(fake, handler)
    let terminal = fake.openWindow(app: .terminal, title: "zsh")
    settle(fake, handler)
    handler.reconciler.move(terminal, toWorkspace: "2")
    settle(fake, handler)
    fake.userFocus(safari)
    settle(fake, handler)
    return (fake, handler, [text, safari, terminal])
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

@MainActor
private func run(_ handler: CommandHandler, _ words: [String]) throws -> String? {
    let response = handler.execute(try Command.parse(words: words))
    #expect(response.ok, "\(words)")
    if case .string(let text)? = response.result { return text }
    return nil
}

@MainActor
@Suite("Query commands")
struct QueryTests {
    @Test("list-windows: --all, --focused, --workspace and the default format")
    func listWindows() throws {
        let (_, handler, ids) = try setUp()
        #expect(
            try run(handler, ["list-windows", "--all"])
                == "\(ids[0].rawValue) | TextEdit | Notes\n\(ids[1].rawValue) | Safari | Start Page\n\(ids[2].rawValue) | Terminal | zsh"
        )
        #expect(
            try run(handler, ["list-windows", "--focused"]) == "\(ids[1].rawValue) | Safari | Start Page")
        #expect(
            try run(handler, ["list-windows", "--workspace", "2"]) == "\(ids[2].rawValue) | Terminal | zsh")
        #expect(
            try run(handler, ["list-windows", "--workspace", "focused", "--format", "%{app-name}"])
                == "TextEdit\nSafari")
        #expect(
            try run(handler, ["list-windows", "--workspace", "visible", "--format", "%{workspace}"])
                == "1\n1\n2")
        #expect(try run(handler, ["list-windows", "--workspace", "7"]) == nil, "nothing to print")
    }

    @Test("--format fields and --json")
    func formatAndJSON() throws {
        let (_, handler, ids) = try setUp()
        let format = "%{window-id}:%{app-bundle-id}:%{app-pid}:%{workspace}:%{monitor-id}:%{monitor-name}"
        #expect(
            try run(handler, ["list-windows", "--workspace", "2", "--format", format])
                == "\(ids[2].rawValue):com.apple.Terminal:501:2:1:LG HDR 4K", "the left display is number 1")
        let response = handler.execute(try Command.parse(words: ["list-windows", "--focused", "--json"]))
        guard case .array(let rows)? = response.result, case .object(let row)? = rows.first else {
            Issue.record("no JSON array: \(String(describing: response.result))")
            return
        }
        #expect(row["window-title"] == .string("Start Page"))
        #expect(row["window-id"] == .number(Double(ids[1].rawValue)))
        #expect(Set(row.keys) == Set(QueryField.windows))
        #expect(throws: CommandError.self) {
            try Command.parse(words: ["list-windows", "--all", "--format", "%{nope}"])
        }
        #expect(throws: CommandError.self) {
            try Command.parse(words: ["list-windows", "--all", "--focused"])
        }
        #expect(try Command.parse("list-windows") == .listWindows, "without options: the full JSON as before")
    }

    @Test("list-workspaces: --all, --focused, --monitor, --empty and --visible")
    func listWorkspaces() throws {
        let (_, handler, _) = try setUp()
        #expect(try run(handler, ["list-workspaces", "--all"]) == "1\n2\n3\n4\n5\n6\n7\n8\n9")
        #expect(try run(handler, ["list-workspaces", "--focused"]) == "1")
        #expect(try run(handler, ["list-workspaces", "--monitor", "1"]) == "2", "the left display")
        #expect(try run(handler, ["list-workspaces", "--monitor", "focused", "--empty", "no"]) == "1")
        #expect(try run(handler, ["list-workspaces", "--all", "--visible", "yes"]) == "1\n2")
        #expect(try run(handler, ["list-workspaces", "--all", "--empty", "no", "--visible", "no"]) == nil)
        #expect(
            try run(
                handler,
                ["list-workspaces", "--visible", "yes", "--format", "%{workspace}%{workspace-is-focused}"])
                == "1true\n2false")
        #expect(throws: CommandError.self) {
            try Command.parse(words: ["list-workspaces", "--monitor", "left"])
        }
    }

    @Test("list-monitors numbers the displays left to right")
    func listMonitors() throws {
        let (_, handler, _) = try setUp()
        #expect(try run(handler, ["list-monitors"]) == "1 | LG HDR 4K\n2 | Built-in Display")
        #expect(
            try run(
                handler,
                ["list-monitors", "--focused", "--format", "%{monitor-id} %{monitor-is-main} %{workspace}"])
                == "2 true 1")
    }
}
