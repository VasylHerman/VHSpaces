import Foundation
import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
private func makeHandler() -> (FakeWindowSystem, CommandHandler) {
    let fake = FakeWindowSystem(screen: screen)
    let reconciler = Reconciler(
        system: fake, workspace: Workspace(name: "1"),
        shouldManage: { $0.app.bundleID != AppInfo.safari.bundleID })
    let handler = CommandHandler(
        reconciler: reconciler,
        settings: RuntimeSettings(trusted: true, allowlist: ["com.apple.Terminal"], dryRun: false))
    return (fake, handler)
}

@MainActor
@Suite("Commands")
struct CommandHandlerTests {
    @Test("debug-state shows the tree, frames, focus and settings")
    func debugState() throws {
        let (fake, handler) = makeHandler()
        let a = fake.openWindow(app: .terminal)
        let b = fake.openWindow(app: .terminal)
        let unmanaged = fake.openWindow(app: .safari)
        handler.reconciler.start()
        fake.userFocus(b)
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()

        let state = handler.debugState()
        #expect(state.workspaces.map(\.notation) == ["h[\(a.rawValue) \(b.rawValue)]"])
        let tree = try #require(state.workspaces.first?.tree)
        #expect(tree.orientation == .horizontal)
        #expect(tree.children?.map(\.window) == [a, b])
        #expect(tree.children?.last?.frame == Rect(x: 600, y: 25, width: 600, height: 800))
        #expect(state.focusedWindow == b)
        #expect(state.lastFocused == b)
        #expect(state.trusted && !state.dryRun)
        #expect(state.allowlist == ["com.apple.Terminal"])
        #expect(state.visibleFrame == screen)
        let other = try #require(state.windows.first { $0.id == unmanaged })
        #expect(!other.managed && other.target == nil && other.workspace == nil)
        let managed = try #require(state.windows.first { $0.id == a })
        #expect(managed.managed && managed.workspace == "1" && managed.target == managed.frame)
    }

    @Test("debug-state over IPC is JSON that names every part")
    func debugStateResponse() throws {
        let (fake, handler) = makeHandler()
        fake.openWindow(app: .terminal)
        handler.reconciler.start()
        let response = handler.handle(IPCRequest(command: "debug-state"))
        #expect(response.ok)
        let result = try #require(response.result)
        for key in [
            "version", "trusted", "dryRun", "allowlist", "gaps", "visibleFrame", "reconcileCount",
            "unresponsiveApps", "workspaces", "windows",
        ] {
            #expect(result[key] != nil, "missing \(key)")
        }
        // The JSON decodes back into the same state.
        let data = try JSONEncoder().encode(result)
        #expect(try JSONDecoder().decode(DebugState.self, from: data) == handler.debugState())
    }

    @Test("list-windows lists every window with whether it is managed")
    func listWindows() throws {
        let (fake, handler) = makeHandler()
        fake.openWindow(app: .terminal)
        fake.openWindow(app: .safari)
        handler.reconciler.start()
        let response = handler.handle(IPCRequest(command: "list-windows"))
        guard case .array(let windows)? = response.result else {
            Issue.record("expected an array, got \(String(describing: response.result))")
            return
        }
        #expect(windows.map { $0["managed"] } == [.bool(true), .bool(false)])
    }

    @Test("ping answers with the version")
    func ping() {
        let (_, handler) = makeHandler()
        guard case .string(let text)? = handler.handle(IPCRequest(command: "ping")).result else {
            Issue.record("expected a string")
            return
        }
        #expect(text.hasPrefix(VHSpacesInfo.versionLine))
    }

    @Test("unknown commands and unexpected arguments are refused")
    func errors() {
        let (_, handler) = makeHandler()
        #expect(handler.handle(IPCRequest(command: "nope")).error?.contains("unknown command 'nope'") == true)
        #expect(
            handler.handle(IPCRequest(command: "ping", args: ["x"])).error?.contains("no arguments") == true)
    }

    @Test("the CLI reference covers every command, in English and Ukrainian")
    func docsCoverCommands() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for page in ["reference/cli.md", "uk/reference/cli.md"] {
            let url = root.appendingPathComponent("docs/src/content/docs/\(page)")
            let text = try String(contentsOf: url, encoding: .utf8)
            for command in CLICommand.all {
                #expect(
                    text.contains("vhspaces \(command.name)"), "\(page) does not document \(command.name)")
            }
        }
    }
}
