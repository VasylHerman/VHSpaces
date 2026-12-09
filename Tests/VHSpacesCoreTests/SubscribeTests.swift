import Foundation
import Testing
import VHSpacesTestSupport

@testable import VHSpacesCore

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
private final class Modes: AppControl {
    var isEnabled = true
    var keybindings = KeybindingStatus()
    var config = ConfigStatus(path: "/tmp/vhspaces.toml", exists: true)
    var launchAtLogin = "notRegistered"
    var mode = "main"
    func reloadConfig() -> ConfigStatus { config }
    func setEnabled(_ enabled: Bool) { isEnabled = enabled }
    func setMode(_ name: String) -> Bool {
        mode = name
        return true
    }
    func restoreWindows() -> RescueResult { RescueResult() }
}

@MainActor
private func setUp() -> (FakeWindowSystem, CommandHandler, [WindowID], Modes) {
    let fake = FakeWindowSystem(screen: screen)
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let modes = Modes()
    handler.control = modes
    let windows = (0..<2).map { _ in fake.openWindow(app: .textEdit) }
    handler.reconciler.start()
    fake.deliverEvents()
    handler.reconciler.reconcileIfNeeded()
    return (fake, handler, windows, modes)
}

/// A value several threads write: what a subscriber received, how many subscribers there are.
private final class Box<T: Sendable>: @unchecked Sendable {
    // @unchecked: `value` is only read and written under `lock`.
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T { lock.withLock { stored } }
    func update(_ change: (inout T) -> Void) { lock.withLock { change(&stored) } }
}

/// Wait up to two seconds for `condition`.
private func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@MainActor
@Suite("subscribe")
struct SubscribeTests {
    @Test("subscribe takes event names or all, and nothing else")
    func parse() throws {
        #expect(try Command.parse("subscribe all") == .subscribe(Set(SubscriptionEvent.allCases)))
        let two = try Command.parse("subscribe mode-changed focus-changed")
        #expect(two == .subscribe([.focusChanged, .modeChanged]))
        #expect(two.words == ["subscribe", "focus-changed", "mode-changed"])
        #expect(throws: CommandError.self) { try Command.parse("subscribe") }
        #expect(throws: CommandError.self) { try Command.parse("subscribe window-moved") }
    }

    @Test("the answer is the current state: workspace, focused window, mode")
    func state() {
        let (fake, handler, windows, modes) = setUp()
        defer { withExtendedLifetime(modes) {} }  // the handler holds it weakly
        fake.userFocus(windows[1])
        let response = handler.execute(.subscribe(Set(SubscriptionEvent.allCases)))
        guard case .array(let events)? = response.result, events.count == 3 else {
            Issue.record("no events in \(response)")
            return
        }
        #expect(
            events.map { $0["event"] }
                == ["workspace-changed", "focus-changed", "mode-changed"].map(JSONValue.string))
        #expect(events[0]["workspace"] == .string("1"))
        #expect(events[1]["window-id"] == .number(Double(windows[1].rawValue)))
        #expect(events[1]["app-name"] == .string("TextEdit"))
        #expect(events[2]["mode"] == .string("main"))
        let some = handler.execute(.subscribe([.modeChanged])).result
        #expect(some == .array([.object(["event": .string("mode-changed"), "mode": .string("main")])]))
    }

    @Test("with a subscriber, workspace, focus and mode changes are published; without, nothing")
    func publish() {
        let (fake, handler, windows, modes) = setUp()
        defer { withExtendedLifetime(modes) {} }  // the handler holds it weakly
        var published: [JSONValue] = []
        handler.onPublish = { _, payload in published.append(payload) }
        #expect(handler.execute(.workspace(2)).ok)
        handler.runHooks()
        #expect(published.isEmpty, "nobody subscribed: nothing collected")

        handler.subscribed = true
        #expect(handler.execute(.workspace(1)).ok)
        handler.runHooks()
        #expect(published.first?["event"] == .string("workspace-changed"))
        #expect(published.first?["workspace"] == .string("1"))
        #expect(published.first?["previous-workspace"] == .string("2"))

        published = []
        fake.userFocus(windows[0])
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        fake.userFocus(windows[1])
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        handler.runHooks()
        #expect(published.count == 1, "a burst of focus changes is one event, with the last window")
        #expect(published.first?["window-id"] == .number(Double(windows[1].rawValue)))

        published = []
        #expect(handler.execute(.mode("service")).ok)
        #expect(handler.execute(.mode("service")).ok)
        #expect(published == [.object(["event": .string("mode-changed"), "mode": .string("service")])])
    }
}

@Suite("subscribe over the socket")
struct SubscribeSocketTests {
    @Test("the client gets the state, then only the events it asked for, and ends when the app stops")
    func stream() async throws {
        let path = NSTemporaryDirectory() + "vhs-\(UUID().uuidString.prefix(8)).sock"
        let state = JSONValue.object(["event": .string("mode-changed"), "mode": .string("main")])
        let server = IPCServer(path: path) { request in
            request.command == "subscribe" ? .success(.array([state])) : .failure("no")
        }
        let subscribers = Box(0)
        server.onSubscribersChanged = { count in subscribers.update { $0 = count } }
        try server.start()
        let received = Box<[JSONValue]>([])
        let done = Box(false)
        DispatchQueue.global().async {
            try? IPCClient.subscribe(IPCRequest(command: "subscribe", args: ["mode-changed"]), to: path) {
                event in
                received.update { $0.append(event) }
            }
            done.update { $0 = true }
        }
        #expect(await eventually { subscribers.value == 1 })
        let service = JSONValue.object(["event": .string("mode-changed"), "mode": .string("service")])
        server.publish(.focusChanged, .object(["event": .string("focus-changed")]))
        server.publish(.modeChanged, service)
        #expect(await eventually { received.value.count == 2 })
        server.stop()
        #expect(await eventually { done.value })
        #expect(received.value == [state, service], "not the focus event: it was not asked for")
        #expect(subscribers.value == 0)
    }

    @Test("a refused subscribe throws with the app's reason")
    func refused() async throws {
        let path = NSTemporaryDirectory() + "vhs-\(UUID().uuidString.prefix(8)).sock"
        let server = IPCServer(path: path) { _ in .failure("not managing") }
        try server.start()
        defer { server.stop() }
        let error = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                do throws(IPCError) {
                    try IPCClient.subscribe(IPCRequest(command: "subscribe", args: ["all"]), to: path) { _ in
                    }
                    continuation.resume(returning: IPCError?.none)
                } catch {
                    continuation.resume(returning: error)
                }
            }
        }
        #expect(error == .refused("not managing"))
    }

    @Test("a subscriber that hangs up is dropped")
    func hangUp() async throws {
        let path = NSTemporaryDirectory() + "vhs-\(UUID().uuidString.prefix(8)).sock"
        let server = IPCServer(path: path) { _ in .success(.array([])) }
        let subscribers = Box(0)
        server.onSubscribersChanged = { count in subscribers.update { $0 = count } }
        try server.start()
        defer { server.stop() }
        let fd = try #require(try IPCSocket.connect(to: path))
        try IPCSocket.writeAll(fd, IPCCoding.encodeLine(IPCRequest(command: "subscribe", args: ["all"])))
        #expect(await eventually { subscribers.value == 1 })
        close(fd)
        #expect(await eventually { subscribers.value == 0 })
    }
}
