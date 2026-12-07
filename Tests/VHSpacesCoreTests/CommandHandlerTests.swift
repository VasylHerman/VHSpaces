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

    @Test("enable, disable and restore-windows go to the app")
    func control() {
        let (fake, handler) = makeHandler()
        let control = FakeControl()
        #expect(handler.handle(IPCRequest(command: "disable")).error?.contains("not available") == true)
        handler.control = control
        #expect(handler.handle(IPCRequest(command: "disable")).result == .string("disabled"))
        #expect(!control.isEnabled)
        #expect(!handler.debugState().enabled && !handler.debugState().managing)
        #expect(handler.handle(IPCRequest(command: "enable")).result == .string("enabled"))
        #expect(handler.debugState().managing)
        #expect(handler.debugState().keybindings.failed == ["alt-l"])
        #expect(
            handler.handle(IPCRequest(command: "reload-config")).error
                == "/tmp/vhspaces.toml: line 2: bad; keeping the previous settings")
        #expect(handler.debugState().config?.error == "line 2: bad")
        #expect(handler.debugState().launchAtLogin == "notRegistered")
        control.nextReload.error = nil
        #expect(
            handler.handle(IPCRequest(command: "reload-config")).result
                == .string("reloaded /tmp/vhspaces.toml"))
        #expect(
            handler.handle(IPCRequest(command: "restore-windows")).result == .string("restored 2 windows"))
        handler.settings.trusted = false
        #expect(handler.debugState().enabled && !handler.debugState().managing)
        #expect(
            handler.handle(IPCRequest(command: "restore-windows")).error?.contains("Accessibility") == true)
        _ = fake
    }

    @Test("mode switches to a binding mode the config has")
    func mode() {
        let (_, handler) = makeHandler()
        let control = FakeControl()
        handler.control = control
        #expect(handler.execute(.mode("service")).ok)
        #expect(control.mode == "service")
        #expect(handler.execute(.mode("resize")).error == "the config has no [mode.resize.binding]")
        #expect(handler.execute(.mode("main")).ok && control.mode == "main")
    }

    @Test("unknown commands and unexpected arguments are refused")
    func errors() {
        let (_, handler) = makeHandler()
        #expect(handler.handle(IPCRequest(command: "nope")).error?.contains("unknown command 'nope'") == true)
        #expect(
            handler.handle(IPCRequest(command: "ping", args: ["x"])).error?.contains("no arguments") == true)
    }
}

@MainActor
private final class FakeControl: AppControl {
    var isEnabled = true
    var keybindings = KeybindingStatus(registered: ["alt-h": "focus left"], failed: ["alt-l"])
    var config = ConfigStatus(path: "/tmp/vhspaces.toml", exists: true)
    var launchAtLogin = "notRegistered"
    var nextReload = ConfigStatus(path: "/tmp/vhspaces.toml", exists: true, error: "line 2: bad")
    func reloadConfig() -> ConfigStatus {
        config = nextReload
        return config
    }
    func setEnabled(_ enabled: Bool) { isEnabled = enabled }
    var mode = "main"
    func setMode(_ name: String) -> Bool {
        guard ["main", "service"].contains(name) else { return false }
        mode = name
        return true
    }
    func restoreWindows() -> RescueResult {
        var result = RescueResult()
        result.moved = [WindowID(1): .zero, WindowID(2): .zero]
        return result
    }
}
