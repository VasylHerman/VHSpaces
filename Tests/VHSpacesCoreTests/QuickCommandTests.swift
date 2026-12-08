import Testing
import VHSpacesCore
import VHSpacesTestSupport

private let main = Rect(x: 0, y: 25, width: 1200, height: 800)

@MainActor
private func setUp(windows count: Int = 3) -> (FakeWindowSystem, CommandHandler, [WindowID]) {
    let fake = FakeWindowSystem(screen: main)
    let handler = CommandHandler(
        reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
        settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
    let windows = (0..<count).map { _ in
        fake.openWindow(app: .textEdit, frame: Rect(x: 100, y: 100, width: 400, height: 300))
    }
    handler.reconciler.start()
    settle(fake, handler)
    return (fake, handler, windows)
}

@MainActor
private func settle(_ fake: FakeWindowSystem, _ handler: CommandHandler) {
    for _ in 0..<5 {
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
    }
}

/// Whether every window is where the layout puts it, or parked when its workspace is hidden.
@MainActor
private func inPlace(_ fake: FakeWindowSystem, _ reconciler: Reconciler) -> Bool {
    let targets = reconciler.layoutFrames()
    return fake.windows().allSatisfy { window in
        if let target = targets[window.id] { return window.frame.isClose(to: target) }
        return Parking.isParked(window.frame, on: fake.visibleFrames())
    }
}

@MainActor
@Suite("Commands lay out from the windows as last seen")
struct QuickCommandTests {
    @Test("a command writes its frames without asking the apps for their windows first")
    func noListing() throws {
        let (fake, handler, windows) = setUp()
        fake.userFocus(windows[0])
        settle(fake, handler)
        let listings = fake.listings
        fake.clearFrameWrites()
        #expect(handler.execute(try Command.parse("move right")).ok)
        #expect(fake.listings == listings, "no listing before the frames are written")
        #expect(!fake.frameWrites.isEmpty)
        #expect(handler.reconciler.needsReconcile, "a full reconcile follows")
        #expect(inPlace(fake, handler.reconciler))
        settle(fake, handler)
        #expect(fake.listings > listings)
        #expect(inPlace(fake, handler.reconciler))
    }

    @Test("switching workspaces parks and shows windows without a listing")
    func workspaceSwitch() throws {
        let (fake, handler, _) = setUp()
        let listings = fake.listings
        #expect(handler.execute(try Command.parse("workspace 2")).ok)
        #expect(fake.listings == listings)
        #expect(inPlace(fake, handler.reconciler), "the windows of 1 are parked")
        let checked = fake.listings  // inPlace lists them
        #expect(handler.execute(try Command.parse("workspace 1")).ok)
        #expect(fake.listings == checked)
        #expect(inPlace(fake, handler.reconciler))
    }

    @Test("a window that closed since the last listing is dropped by the reconcile that follows")
    func closedMeanwhile() throws {
        let (fake, handler, windows) = setUp()
        fake.userFocus(windows[0])
        settle(fake, handler)
        fake.closeWindow(windows[2])  // its event not delivered yet
        #expect(handler.execute(try Command.parse("move right")).ok)
        settle(fake, handler)
        #expect(handler.reconciler.workspace.windowIDs.count == 2)
        #expect(!handler.reconciler.workspace.contains(windows[2]))
        #expect(inPlace(fake, handler.reconciler))
    }

    @Test("a window moved since the last listing goes back to its place in the reconcile after")
    func movedMeanwhile() throws {
        let (fake, handler, windows) = setUp()
        fake.userFocus(windows[0])
        settle(fake, handler)
        fake.userSetFrame(Rect(x: 300, y: 300, width: 200, height: 200), of: windows[1])
        #expect(handler.execute(try Command.parse("move right")).ok)
        settle(fake, handler)
        #expect(inPlace(fake, handler.reconciler))
    }

    @Test("with a busy app, a frame on its way is not asked for again, and its answer is learned")
    func busyApp() throws {
        let (fake, handler, windows) = setUp()
        fake.writesLater = true
        fake.userFocus(windows[0])
        fake.deliverEvents()
        handler.reconciler.reconcileIfNeeded()
        let requests = fake.frameRequests.count
        #expect(handler.execute(try Command.parse("move right")).ok)
        let asked = fake.frameRequests.count - requests
        #expect(asked > 0)
        handler.reconciler.reconcile()  // before the app made the writes
        #expect(fake.frameRequests.count - requests == asked, "not asked again while on its way")
        settle(fake, handler)
        #expect(inPlace(fake, handler.reconciler))
    }

    @Test("a busy terminal still gets its size steps learned")
    func busyStepped() {
        let fake = FakeWindowSystem(screen: main)
        fake.writesLater = true
        let reconciler = Reconciler(system: fake, workspace: Workspace(name: "1"))
        let windows = (0..<2).map { _ in fake.openWindow(app: .textEdit) }
        for id in windows { fake.setSizeStep(Size(width: 7, height: 7), of: id) }
        reconciler.start()
        for _ in 0..<10 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
        let frames = fake.windows().filter { windows.contains($0.id) }.map(\.frame).sorted {
            $0.minX < $1.minX
        }
        #expect(frames.count == 2)
        #expect(frames[0].maxX <= frames[1].minX, "side by side, no overlap: \(frames)")
        #expect(reconciler.minimumSizes.isEmpty, "steps, not minimum sizes")
        fake.clearFrameWrites()
        for _ in 0..<5 {
            fake.deliverEvents()
            reconciler.reconcileIfNeeded()
        }
        #expect(fake.frameWrites.isEmpty, "settled")
    }

    @Test("before the first reconcile a command lists the windows as before")
    func firstCommand() throws {
        let fake = FakeWindowSystem(screen: main)
        let handler = CommandHandler(
            reconciler: Reconciler(system: fake, workspace: Workspace(name: "1")),
            settings: RuntimeSettings(trusted: true, allowlist: [], dryRun: false))
        let result = handler.reconciler.layOut()
        #expect(!result.quick)
        #expect(fake.listings == 1)
    }
}
