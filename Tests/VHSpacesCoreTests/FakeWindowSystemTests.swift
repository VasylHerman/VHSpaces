import Testing
import VHSpacesCore
import VHSpacesTestSupport

@MainActor
@Suite("FakeWindowSystem")
struct FakeWindowSystemTests {
    let fake = FakeWindowSystem()

    @Test("opening a window lists it, focuses it and queues events")
    func openWindow() {
        let id = fake.openWindow(app: .terminal, title: "zsh")
        #expect(fake.windows().map(\.id) == [id])
        #expect(fake.focusedWindowID() == id)
        #expect(fake.pendingEvents == [.windowCreated(id), .appActivated(501), .windowFocused(id)])
    }

    @Test("events are delivered only by deliverEvents, in order")
    func delivery() {
        var received: [WindowSystemEvent] = []
        fake.onEvent = { received.append($0) }
        let a = fake.openWindow(app: .terminal, focus: false)
        let b = fake.openWindow(app: .terminal, focus: false)
        #expect(received.isEmpty)
        fake.deliverEvents()
        #expect(received == [.windowCreated(a), .windowCreated(b)])
        #expect(fake.pendingEvents.isEmpty)
        #expect(fake.deliveredEvents == received)
    }

    @Test("events queued while delivering are delivered in the same turn")
    func reentrantDelivery() throws {
        let id = fake.openWindow(app: .terminal, focus: false)
        fake.onEvent = { [fake] event in
            if case .windowCreated = event {
                _ = try? fake.setFrame(Rect(x: 0, y: 0, width: 10, height: 10), of: id)
            }
        }
        let delivered = fake.deliverEvents()
        #expect(delivered == [.windowCreated(id), .windowMoved(id), .windowResized(id)])
    }

    @Test("a feedback loop stops at the limit instead of hanging")
    func feedbackLoopLimit() {
        let id = fake.openWindow(app: .terminal, focus: false)
        var toggle = false
        fake.onEvent = { [fake] _ in
            toggle.toggle()
            let x: Double = toggle ? 0 : 10
            _ = try? fake.setFrame(Rect(x: x, y: 0, width: 10, height: 10), of: id)
        }
        let delivered = fake.deliverEvents(limit: 50)
        #expect(delivered.count == 50)
        #expect(!fake.pendingEvents.isEmpty)
    }

    @Test("setFrame records the write and returns the frame the window took")
    func setFrame() throws {
        let id = fake.openWindow(app: .safari)
        let target = Rect(x: 0, y: 25, width: 720, height: 875)
        let actual = try fake.setFrame(target, of: id)
        #expect(actual == target)
        #expect(fake.windows().first?.frame == target)
        #expect(fake.frameWrites == [.init(window: id, requested: target, actual: target)])
    }

    @Test("an app with a minimum size refuses a smaller frame")
    func minimumSize() throws {
        let id = fake.openWindow(app: .safari)
        fake.setMinimumSize(Size(width: 500, height: 400), of: id)
        let actual = try fake.setFrame(Rect(x: 0, y: 0, width: 300, height: 900), of: id)
        #expect(actual == Rect(x: 0, y: 0, width: 500, height: 900))
    }

    @Test("writing the same frame queues no events")
    func sameFrameNoEvents() throws {
        let frame = Rect(x: 0, y: 0, width: 10, height: 10)
        let id = fake.openWindow(app: .terminal, frame: frame, focus: false)
        fake.deliverEvents()
        try fake.setFrame(frame, of: id)
        #expect(fake.pendingEvents.isEmpty)
    }

    @Test("unknown and failing windows throw")
    func errors() {
        let missing = WindowID(1)
        #expect(throws: WindowSystemError.windowNotFound(missing)) {
            try fake.setFrame(.zero, of: missing)
        }
        let id = fake.openWindow(app: .terminal)
        fake.failingWindows = [id]
        #expect(throws: WindowSystemError.operationFailed(id, reason: "simulated failure")) {
            try fake.focus(id)
        }
        #expect(fake.frameWrites.isEmpty)
    }

    @Test("focusing another app's window activates that app")
    func focusActivatesApp() throws {
        let terminal = fake.openWindow(app: .terminal)
        let terminal2 = fake.openWindow(app: .terminal)
        let safari = fake.openWindow(app: .safari)
        fake.deliverEvents()
        try fake.focus(terminal)
        #expect(fake.deliverEvents() == [.appActivated(501), .windowFocused(terminal)])
        try fake.focus(terminal2)
        #expect(fake.deliverEvents() == [.windowFocused(terminal2)])
        fake.userFocus(safari)
        #expect(fake.focusedWindowID() == safari)
    }

    @Test("closing the focused window leaves nothing focused")
    func closeFocused() {
        let id = fake.openWindow(app: .terminal)
        fake.deliverEvents()
        fake.closeWindow(id)
        #expect(fake.windows().isEmpty)
        #expect(fake.focusedWindowID() == nil)
        #expect(fake.deliverEvents() == [.windowDestroyed(id)])
    }

    @Test("quitting an app closes its windows, then terminates it")
    func quitApp() {
        let a = fake.openWindow(app: .terminal, focus: false)
        let other = fake.openWindow(app: .safari, focus: false)
        let b = fake.openWindow(app: .terminal, focus: false)
        fake.deliverEvents()
        fake.quitApp(501)
        #expect(fake.windows().map(\.id) == [other])
        #expect(fake.deliverEvents() == [.windowDestroyed(a), .windowDestroyed(b), .appTerminated(501)])
    }

    @Test("minimizing and fullscreen change tileability")
    func minimizeAndFullscreen() {
        let id = fake.openWindow(app: .terminal)
        fake.deliverEvents()
        fake.setMinimized(id, true)
        #expect(fake.windows().first?.isTileable == false)
        #expect(fake.focusedWindowID() == nil)
        fake.setMinimized(id, true)  // no change, no event
        fake.setMinimized(id, false)
        fake.setFullscreen(id, true)
        #expect(fake.windows().first?.isTileable == false)
        #expect(
            fake.deliverEvents() == [.windowMinimized(id), .windowDeminimized(id), .windowResized(id)])
    }

    @Test("a user drag changes the frame without a recorded write")
    func userDrag() {
        let id = fake.openWindow(app: .terminal, focus: false)
        fake.deliverEvents()
        fake.userSetFrame(Rect(x: 5, y: 5, width: 800, height: 600), of: id)
        #expect(fake.frameWrites.isEmpty)
        #expect(fake.deliverEvents() == [.windowMoved(id)])
    }

    @Test("screen changes are reported")
    func screenChange() {
        let frame = Rect(x: 0, y: 25, width: 2560, height: 1415)
        fake.changeScreen(to: frame)
        #expect(fake.visibleFrame() == frame)
        #expect(fake.deliverEvents() == [.screensChanged])
    }
}
