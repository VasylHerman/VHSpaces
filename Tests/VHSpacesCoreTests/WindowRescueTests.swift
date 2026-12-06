import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let screen = Rect(x: 0, y: 25, width: 1200, height: 800)
private let second = Rect(x: 1200, y: 0, width: 1000, height: 800)

@MainActor
@Suite("Window rescue")
struct WindowRescueTests {
    @Test(
        "a window is reachable when enough of its top edge is on a display",
        arguments: [
            (Rect(x: 100, y: 100, width: 500, height: 400), true),
            (Rect(x: -450, y: 100, width: 500, height: 400), false),  // 50 pt of the top on screen
            (Rect(x: -400, y: 100, width: 500, height: 400), true),  // 100 pt
            (Rect(x: 1150, y: 100, width: 500, height: 400), true),  // across both displays
            (Rect(x: 1199, y: 824, width: 500, height: 400), false),  // parked in the corner
            (Rect(x: 100, y: -300, width: 500, height: 400), false),  // title bar above the screen
            (Rect(x: 100, y: 815, width: 500, height: 400), false),  // only 10 pt of the top visible
            (Rect(x: 3000, y: 100, width: 500, height: 400), false),  // beyond every display
            (Rect(x: 1300, y: 100, width: 500, height: 400), true),  // on the second display
            (Rect(x: 100, y: 100, width: 60, height: 15), true),  // tiny windows count whole
        ])
    func reachable(frame: Rect, expected: Bool) {
        #expect(WindowRescue.isReachable(frame, on: [screen, second]) == expected)
    }

    @Test("a rescued frame is the nearest one inside the screen, shrunk if needed")
    func movedInto() {
        #expect(
            WindowRescue.frame(Rect(x: 1199, y: 824, width: 500, height: 400), movedInto: screen)
                == Rect(x: 700, y: 425, width: 500, height: 400))
        #expect(
            WindowRescue.frame(Rect(x: -900, y: -50, width: 2000, height: 300), movedInto: screen)
                == Rect(x: 0, y: 25, width: 1200, height: 300))
    }

    @Test("only unreachable windows of included apps are moved; minimized ones stay")
    func run() {
        let fake = FakeWindowSystem(screen: screen)
        fake.otherScreens = [second]
        let parked = fake.openWindow(app: .terminal, frame: Rect(x: 1199, y: 824, width: 500, height: 400))
        let onSecond = fake.openWindow(app: .terminal, frame: Rect(x: 1300, y: 100, width: 500, height: 400))
        let visible = fake.openWindow(app: .terminal, frame: Rect(x: 10, y: 30, width: 500, height: 400))
        let otherApp = fake.openWindow(app: .safari, frame: Rect(x: 5000, y: 0, width: 500, height: 400))
        let minimized = fake.openWindow(app: .terminal, frame: Rect(x: 5000, y: 0, width: 500, height: 400))
        fake.setMinimized(minimized, true)

        let result = WindowRescue.run(fake, including: { $0.app.bundleID == AppInfo.terminal.bundleID })
        #expect(result.moved == [parked: Rect(x: 700, y: 425, width: 500, height: 400)])
        #expect(fake.frameWrites.map(\.window) == [parked])
        #expect(
            WindowRescue.isReachable(fake.windows().first { $0.id == parked }?.frame ?? .zero, on: [screen]))
        _ = (onSecond, visible, otherApp)

        // Running it again finds nothing to do.
        fake.clearFrameWrites()
        #expect(WindowRescue.run(fake, including: { _ in true }).moved.keys.sorted() == [otherApp])
    }

    @Test("dry run reports but does not move")
    func dryRun() {
        let fake = FakeWindowSystem(screen: screen)
        let parked = fake.openWindow(app: .terminal, frame: Rect(x: 1199, y: 824, width: 500, height: 400))
        let result = WindowRescue.run(fake, including: { _ in true }, dryRun: true)
        #expect(result.moved.keys.sorted() == [parked])
        #expect(fake.frameWrites.isEmpty)
    }

    @Test("a failing window does not stop the others")
    func failures() {
        let fake = FakeWindowSystem(screen: screen)
        let a = fake.openWindow(app: .terminal, frame: Rect(x: 5000, y: 0, width: 500, height: 400))
        let b = fake.openWindow(app: .terminal, frame: Rect(x: 6000, y: 0, width: 500, height: 400))
        fake.failingWindows = [a]
        let result = WindowRescue.run(fake, including: { _ in true })
        #expect(result.failures.keys.sorted() == [a])
        #expect(result.moved.keys.sorted() == [a, b])
        #expect(fake.frameWrites.contains { $0.window == b })
    }
}
