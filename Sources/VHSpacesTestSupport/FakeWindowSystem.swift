import VHSpacesCore

/// In-memory `WindowSystem` for tests: no permissions, no real windows, fully scriptable.
///
/// Like the Accessibility API, events are not delivered inside the call that caused them.
/// They are queued and delivered by `deliverEvents()`, the test's stand-in for a run loop
/// turn. VHSpaces' own frame writes also queue `windowMoved` / `windowResized` events, as the
/// real system does, so tests catch feedback loops.
@MainActor
public final class FakeWindowSystem: WindowSystem {
    /// One `setFrame` call: what was asked for and what the window ended up with.
    public struct FrameWrite: Hashable, Sendable {
        public var window: WindowID
        public var requested: Rect
        public var actual: Rect

        public init(window: WindowID, requested: Rect, actual: Rect) {
            self.window = window
            self.requested = requested
            self.actual = actual
        }
    }

    public var onEvent: (@MainActor (WindowSystemEvent) -> Void)?

    /// The usable area of the main display.
    public var screen: Rect

    /// More displays, beside the main one.
    public var otherScreens: [Rect] = []

    /// Every `setFrame` call, in order.
    public private(set) var frameWrites: [FrameWrite] = []

    /// Every event delivered to `onEvent`, in order.
    public private(set) var deliveredEvents: [WindowSystemEvent] = []

    /// Events queued and not yet delivered.
    public private(set) var pendingEvents: [WindowSystemEvent] = []

    /// Like macOS keeping a window's top above the Dock: `setFrame` puts no window's top edge
    /// lower than this. Nil: no limit.
    public var lowestTop: Double?

    /// Windows whose `setFrame` and `focus` fail, like a hung app.
    public var failingWindows: Set<WindowID> = []

    /// Apps that do not answer: their windows are left out of `windows()`, like a hung app
    /// that hits the Accessibility timeout.
    public var hungApps: Set<ProcessID> = []

    private var windowList: [WindowInfo] = []
    private var minimumSizes: [WindowID: Size] = [:]
    private var fixedSizes: Set<WindowID> = []
    private var sizeSteps: [WindowID: (step: Size, base: Size)] = [:]
    /// Windows that take any size when asked, then go back to this one on their own.
    private var settlesAt: [WindowID: Size] = [:]
    private var snapBacks: Set<WindowID> = []
    private var focused: WindowID?
    private var nextWindowID: UInt32 = 100

    public init(screen: Rect = Rect(x: 0, y: 25, width: 1440, height: 875)) {
        self.screen = screen
    }

    // MARK: - WindowSystem

    /// How often `windows()` was called: each call asks every app for its windows.
    public private(set) var listings = 0

    public func windows() -> [WindowInfo] {
        listings += 1
        return windowList.filter { !hungApps.contains($0.app.pid) && !otherSpace.contains($0.id) }
    }

    /// Windows on another macOS Space than the one shown: left out of `windows()`.
    public private(set) var otherSpace: Set<WindowID> = []

    public var windowsElsewhere: [WindowInfo] {
        windowList.filter { otherSpace.contains($0.id) && !hungApps.contains($0.app.pid) }
    }

    /// macOS shows the Space of a window in native fullscreen: every other window is on another
    /// Space now, as Accessibility sees it.
    public func showFullscreenSpace(of window: WindowID) {
        otherSpace = Set(windowList.map(\.id).filter { $0 != window })
        focused = window
        pendingEvents.append(.windowFocused(window))
    }

    /// macOS shows the desktop again, with `focusing` focused: the windows in native fullscreen
    /// are on their own Spaces.
    public func showDesktop(focusing window: WindowID) {
        otherSpace = Set(windowList.filter(\.isFullscreen).map(\.id))
        focused = window
        pendingEvents.append(.windowFocused(window))
    }

    public var unresponsiveApps: Set<ProcessID> {
        hungApps.intersection(windowList.map(\.app.pid))
    }

    public func focusedWindowID() -> WindowID? { focused }

    public func visibleFrame() -> Rect { screen }

    public func visibleFrames() -> [Rect] { [screen] + otherScreens }

    /// The displays' names, main first; empty unless a test sets them.
    public var screenNames: [String] = []

    public func displayNames() -> [String] { screenNames }

    @discardableResult
    public func setFrame(_ frame: Rect, of window: WindowID) throws(WindowSystemError) -> Rect {
        let index = try indexOf(window)
        guard !failingWindows.contains(window) else {
            throw .operationFailed(window, reason: "simulated failure")
        }
        var actual = frame
        if let lowestTop {
            actual.origin.y = min(actual.origin.y, lowestTop)
        }
        if fixedSizes.contains(window) {
            actual.size = windowList[index].frame.size
        }
        if let (step, base) = sizeSteps[window] {
            actual.size.width = base.width + ((actual.width - base.width) / step.width).rounded() * step.width
            actual.size.height =
                base.height + ((actual.height - base.height) / step.height).rounded() * step.height
        }
        if let minimum = minimumSizes[window] {
            actual.size.width = max(actual.width, minimum.width)
            actual.size.height = max(actual.height, minimum.height)
        }
        let old = windowList[index].frame
        windowList[index].frame = actual
        frameWrites.append(FrameWrite(window: window, requested: frame, actual: actual))
        queueFrameEvents(window, from: old, to: actual)
        if let size = settlesAt[window], actual.size != size { snapBacks.insert(window) }
        return actual
    }

    /// Makes the write at once, like a quick app, and queues the answer: Core learns from it when
    /// events are delivered, as from a real app's worker.
    public func requestFrame(_ frame: Rect, of window: WindowID, target: Rect, probe: Bool) {
        frameRequests.append((window, frame))
        if writesLater {
            delayedWrites.append { [unowned self] in
                self.write(frame, of: window, target: target, probe: probe)
            }
            return
        }
        write(frame, of: window, target: target, probe: probe)
    }

    /// Like a busy app: frame requests are made only at the next `deliverEvents()`.
    public var writesLater = false
    /// Every frame request, made yet or not.
    public private(set) var frameRequests: [(window: WindowID, frame: Rect)] = []
    private var delayedWrites: [() -> Void] = []

    private func write(_ frame: Rect, of window: WindowID, target: Rect, probe: Bool) {
        var answer = FrameAnswer(window: window, target: target)
        do {
            let first = try setFrame(frame, of: window)
            answer.first = first
            if probe, let smaller = Reconciler.probe(for: target, after: first) {
                answer.second = try setFrame(smaller, of: window)
            }
        } catch {
            answer.error = error
        }
        pendingEvents.append(.frameSet(answer))
    }

    public func focus(_ window: WindowID) throws(WindowSystemError) {
        let index = try indexOf(window)
        guard !failingWindows.contains(window) else {
            throw .operationFailed(window, reason: "simulated failure")
        }
        setFocus(windowList[index])
    }

    public func close(_ window: WindowID) throws(WindowSystemError) {
        _ = try indexOf(window)
        guard !failingWindows.contains(window) else {
            throw .operationFailed(window, reason: "simulated failure")
        }
        closeWindow(window)
    }

    public func setNativeFullscreen(_ window: WindowID, _ on: Bool) throws(WindowSystemError) {
        _ = try indexOf(window)
        guard !failingWindows.contains(window) else {
            throw .operationFailed(window, reason: "simulated failure")
        }
        setFullscreen(window, on)
    }

    /// Apps asked to quit through `quit(_:)`; they quit at once.
    public private(set) var quitRequests: [ProcessID] = []

    /// Apps hidden with `hideApp(_:)`.
    public private(set) var hidden: Set<ProcessID> = []

    public func hiddenApps() -> Set<ProcessID> { hidden }

    /// Hide an app like cmd-h: its windows stay where they are, out of sight.
    public func hideApp(_ pid: ProcessID) {
        guard hidden.insert(pid).inserted else { return }
        pendingEvents.append(.appHidden(pid))
    }

    /// Show a hidden app again, like clicking it in the Dock.
    public func unhide(_ app: ProcessID) {
        guard hidden.remove(app) != nil else { return }
        pendingEvents.append(.windowsChanged(app))
    }

    public func quit(_ app: ProcessID) {
        quitRequests.append(app)
        quitApp(app)
    }

    /// Where the mouse pointer is; the user moves it by setting this.
    public var mouse = Point.zero
    /// Every `moveMouse` call, oldest first.
    public private(set) var mouseMoves: [Point] = []

    public func mouseLocation() -> Point { mouse }

    public func moveMouse(to point: Point) {
        mouse = point
        mouseMoves.append(point)
    }

    // MARK: - Scripting what the user and apps do

    /// Open a window, like an app does. It gets focus unless `focus` is false.
    @discardableResult
    public func openWindow(
        app: AppInfo,
        title: String = "",
        frame: Rect = Rect(x: 100, y: 100, width: 800, height: 600),
        kind: WindowKind = .standard,
        focus: Bool = true
    ) -> WindowID {
        let id = WindowID(nextWindowID)
        nextWindowID += 1
        let window = WindowInfo(id: id, app: app, title: title, frame: frame, kind: kind)
        windowList.append(window)
        pendingEvents.append(.windowCreated(id))
        if focus {
            setFocus(window)
        }
        return id
    }

    /// Close a window. If it had focus, nothing is focused afterwards.
    public func closeWindow(_ window: WindowID) {
        guard let index = windowList.firstIndex(where: { $0.id == window }) else { return }
        windowList.remove(at: index)
        minimumSizes[window] = nil
        fixedSizes.remove(window)
        sizeSteps[window] = nil
        if focused == window {
            focused = nil
        }
        pendingEvents.append(.windowDestroyed(window))
    }

    /// Quit an app: its windows close, then the app terminates.
    public func quitApp(_ pid: ProcessID) {
        for window in windowList where window.app.pid == pid {
            closeWindow(window.id)
        }
        pendingEvents.append(.appTerminated(pid))
    }

    /// The user drags or resizes a window by hand.
    public func userSetFrame(_ frame: Rect, of window: WindowID) {
        guard let index = windowList.firstIndex(where: { $0.id == window }) else { return }
        let old = windowList[index].frame
        windowList[index].frame = frame
        queueFrameEvents(window, from: old, to: frame)
    }

    /// The user focuses a window, e.g. by clicking it.
    public func userFocus(_ window: WindowID) {
        guard let info = windowList.first(where: { $0.id == window }) else { return }
        setFocus(info)
    }

    public func setMinimized(_ window: WindowID, _ minimized: Bool) {
        guard let index = windowList.firstIndex(where: { $0.id == window }),
            windowList[index].isMinimized != minimized
        else { return }
        windowList[index].isMinimized = minimized
        if minimized && focused == window {
            focused = nil
        }
        pendingEvents.append(minimized ? .windowMinimized(window) : .windowDeminimized(window))
    }

    public func setFullscreen(_ window: WindowID, _ fullscreen: Bool) {
        guard let index = windowList.firstIndex(where: { $0.id == window }) else { return }
        windowList[index].isFullscreen = fullscreen
        pendingEvents.append(.windowResized(window))
    }

    /// The window changes what it looks like to Accessibility, without a notification, like a
    /// window that gets its title bar buttons a moment after it was created. Only an app-wide
    /// `windowsChanged` event follows, as the observer's second look sends.
    public func setKind(_ window: WindowID, _ kind: WindowKind) {
        guard let index = windowList.firstIndex(where: { $0.id == window }) else { return }
        windowList[index].kind = kind
        pendingEvents.append(.windowsChanged(windowList[index].app.pid))
    }

    /// The app refuses to be smaller than `size`, like many real apps.
    public func setMinimumSize(_ size: Size, of window: WindowID) {
        minimumSizes[window] = size
    }

    /// The window takes sizes in steps, rounding to the nearest, like Terminal's character cells.
    public func setSizeStep(_ step: Size, base: Size = Size(width: 0, height: 0), of window: WindowID) {
        sizeSteps[window] = (step, base)
    }

    /// The window takes the size it is asked for, then goes back to `size` on its own before the
    /// next events are delivered, like a Terminal window that settles on its own number of rows.
    public func setSettlesAt(_ size: Size, of window: WindowID) {
        settlesAt[window] = size
    }

    /// The window can move but never changes size, like Calculator.
    public func setFixedSize(of window: WindowID) {
        fixedSizes.insert(window)
    }

    /// Displays were added, removed or rearranged: the main one and the others.
    public func changeScreens(main: Rect, others: [Rect]) {
        screen = main
        otherScreens = others
        pendingEvents.append(.screensChanged)
    }

    /// Displays were added, removed or rearranged.
    public func changeScreen(to frame: Rect) {
        screen = frame
        pendingEvents.append(.screensChanged)
    }

    /// Queue any event, for cases the helpers above do not cover.
    public func queue(_ event: WindowSystemEvent) {
        pendingEvents.append(event)
    }

    /// Deliver queued events in order, including events queued while delivering, like a run
    /// loop turn. Stops after `limit` events so a feedback loop fails the test instead of
    /// hanging it. Returns the delivered events.
    @discardableResult
    public func deliverEvents(limit: Int = 1000) -> [WindowSystemEvent] {
        let writes = delayedWrites
        delayedWrites = []
        for write in writes { write() }
        for window in snapBacks.sorted() {
            guard let size = settlesAt[window], let index = windowList.firstIndex(where: { $0.id == window })
            else { continue }
            var frame = windowList[index].frame
            frame.size = size
            userSetFrame(frame, of: window)
        }
        snapBacks = []
        var delivered: [WindowSystemEvent] = []
        while !pendingEvents.isEmpty && delivered.count < limit {
            let event = pendingEvents.removeFirst()
            delivered.append(event)
            deliveredEvents.append(event)
            onEvent?(event)
        }
        return delivered
    }

    /// Forget recorded frame writes, e.g. after setting up a scenario.
    public func clearFrameWrites() {
        frameWrites.removeAll()
    }

    // MARK: - Private

    private func indexOf(_ window: WindowID) throws(WindowSystemError) -> Int {
        guard let index = windowList.firstIndex(where: { $0.id == window }) else {
            throw .windowNotFound(window)
        }
        return index
    }

    private func setFocus(_ window: WindowInfo) {
        guard focused != window.id else { return }
        let previousApp = focused.flatMap { id in windowList.first { $0.id == id }?.app.pid }
        focused = window.id
        if previousApp != window.app.pid {
            pendingEvents.append(.appActivated(window.app.pid))
        }
        pendingEvents.append(.windowFocused(window.id))
    }

    private func queueFrameEvents(_ window: WindowID, from old: Rect, to new: Rect) {
        if old.origin != new.origin {
            pendingEvents.append(.windowMoved(window))
        }
        if old.size != new.size {
            pendingEvents.append(.windowResized(window))
        }
    }
}

extension AppInfo {
    /// Sample apps for tests.
    public static let terminal = AppInfo(pid: 501, bundleID: "com.apple.Terminal", name: "Terminal")
    public static let safari = AppInfo(pid: 502, bundleID: "com.apple.Safari", name: "Safari")
    public static let textEdit = AppInfo(pid: 503, bundleID: "com.apple.TextEdit", name: "TextEdit")
}
