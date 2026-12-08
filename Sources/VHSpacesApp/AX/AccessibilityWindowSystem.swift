import AppKit
import ApplicationServices
import OSLog
import VHSpacesCore

/// `WindowSystem` backed by the macOS Accessibility API.
///
/// Each app's windows are listed on its own `AppWorker` thread, all apps at once; `windows()`
/// waits for them only until `listingDeadline`. `WindowEventObserver` feeds `onEvent`.
@MainActor
final class AccessibilityWindowSystem: WindowSystem {
    var onEvent: (@MainActor (WindowSystemEvent) -> Void)?
    private(set) var unresponsiveApps: Set<ProcessID> = []
    private let clock = ContinuousClock()
    private let workers: AppWorkers
    /// Each app's windows as its last listing found them.
    private var listed: [pid_t: AppWorker.Listing] = [:]
    /// Apps whose listing was asked for and has not come back yet, and since when.
    private var pending: [pid_t: ContinuousClock.Instant] = [:]
    private let inbox = ListingInbox()
    /// How long `windows()` waits for the apps. An app that takes longer adds its windows as last
    /// listed; when its listing comes and differs, another reconcile follows. The first listing,
    /// and `waitingForEveryApp`, wait up to a second, so nothing is missed at the start or when
    /// windows are restored.
    private var listingDeadline: Duration = .milliseconds(40)
    private var primed = false

    init(workers: AppWorkers = AppWorkers()) {
        self.workers = workers
    }

    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ax")
    private var appElements: [pid_t: AXUIElement] = [:]
    /// Window elements by ID, from the listings.
    private var windowElements: [WindowID: (element: AXUIElement, pid: pid_t)] = [:]
    /// Windows whose size the app does not let anyone set (Calculator): only moved.
    private var fixedSize: Set<WindowID> = []

    // MARK: - WindowSystem

    func windows() -> [WindowInfo] {
        let apps = regularApps()
        let running = Set(apps.map(\.processIdentifier))
        listed = listed.filter { running.contains($0.key) }
        pending = pending.filter { running.contains($0.key) }
        let group = DispatchGroup()
        let inbox = inbox
        for app in apps {
            let pid = app.processIdentifier
            guard pending[pid] == nil else { continue }  // still listing: one at a time per app
            pending[pid] = clock.now
            let info = AppInfo(
                pid: pid, bundleID: app.bundleIdentifier,
                name: app.localizedName ?? app.bundleIdentifier ?? "pid \(pid)")
            group.enter()
            workers.worker(for: pid).list(info) { [weak self] listing in
                inbox.put(pid, listing)
                group.leave()
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.absorbLate() } }
            }
        }
        let deadline = primed ? listingDeadline : .seconds(1)
        primed = true
        _ = group.wait(timeout: .now() + deadline.seconds)
        absorb()

        var result: [WindowInfo] = []
        var elements: [WindowID: (element: AXUIElement, pid: pid_t)] = [:]
        var unresponsive: Set<ProcessID> = []
        let now = clock.now
        for pid in running {
            if let since = pending[pid], listed[pid] == nil || since.duration(to: now) > .seconds(1) {
                unresponsive.insert(pid)  // never listed yet, or stuck: its windows are kept
            }
            guard let listing = listed[pid] else { continue }
            if listing.timedOut { unresponsive.insert(pid) }
            result += listing.windows
            for (id, handle) in listing.elements { elements[id] = (handle.element, pid) }
        }
        windowElements = elements
        fixedSize.formIntersection(elements.keys)
        unresponsiveApps = unresponsive
        // Stable order: by app, then by window ID.
        return result.sorted { ($0.app.pid, $0.id) < ($1.app.pid, $1.id) }
    }

    /// Runs `body` with every app's listing waited for, up to a second each time: restoring
    /// windows must not miss any.
    func waitingForEveryApp<T>(_ body: () -> T) -> T {
        let saved = listingDeadline
        listingDeadline = .seconds(1)
        defer { listingDeadline = saved }
        return body()
    }

    /// Takes the listings that came back. A listing that timed out keeps the windows of the one
    /// before, so a busy app's windows stay where they are. Returns the apps whose windows changed.
    @discardableResult
    private func absorb() -> [pid_t] {
        var changed: [pid_t] = []
        for (pid, listing) in inbox.take() {
            pending[pid] = nil
            let before = listed[pid]
            if listing.took >= .milliseconds(20) {
                let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
                logger.info("listed \(name, privacy: .public) in \(listing.took, privacy: .public)")
            }
            if listing.timedOut {
                logger.notice("pid \(pid) did not answer in time; keeping its windows")
                listed[pid] = AppWorker.Listing(
                    windows: before?.windows ?? [], elements: before?.elements ?? [:], timedOut: true,
                    took: listing.took)
            } else {
                listed[pid] = listing
                if before?.windows != listing.windows { changed.append(pid) }
            }
        }
        return changed
    }

    /// A listing that missed the deadline: if the app's windows changed, reconcile again.
    private func absorbLate() {
        for pid in absorb() { onEvent?(.windowsChanged(pid)) }
    }

    func focusedWindowID() -> WindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        // Asks the frontmost app, which may be busy (starting up): over 10 ms shows in the log.
        let start = clock.now
        defer {
            let took = start.duration(to: clock.now)
            if took >= .milliseconds(10) {
                logger.info(
                    "focus \(app.localizedName ?? "?", privacy: .public) took \(took, privacy: .public)")
            }
        }
        guard let window = element(for: app.processIdentifier).element(AX.Attribute.focusedWindow),
            let id = window.windowID
        else { return nil }
        return WindowID(id)
    }

    func visibleFrame() -> Rect {
        guard let screen = NSScreen.screens.first else { return .zero }
        return ScreenGeometry.axRect(fromAppKit: screen.visibleFrame)
    }

    func visibleFrames() -> [Rect] {
        NSScreen.screens.map { ScreenGeometry.axRect(fromAppKit: $0.visibleFrame) }
    }

    func displayNames() -> [String] {
        NSScreen.screens.map(\.localizedName)
    }

    @discardableResult
    func setFrame(_ frame: Rect, of window: WindowID) throws(WindowSystemError) -> Rect {
        let element = try windowElement(window)
        // Every call waits for the app: one over 10 ms shows in the log, like a slow listing.
        let writeStart = clock.now
        defer {
            let took = writeStart.duration(to: clock.now)
            if took >= .milliseconds(10) {
                let app = windowElements[window].flatMap { NSRunningApplication(processIdentifier: $0.pid) }
                logger.info(
                    "write \(app?.localizedName ?? "?", privacy: .public) \(window, privacy: .public) took \(took, privacy: .public)"
                )
            }
        }
        let size = CGSize(width: frame.width, height: frame.height)
        let origin = CGPoint(x: frame.minX, y: frame.minY)
        // Every call waits for the app, so set only what changes: hiding and showing workspaces
        // only moves windows. When both change: size, position, size, because some apps clamp a
        // new size against the old position (or the other way round), and setting the size again
        // after moving lands on the requested frame.
        let values = element.attributes([AX.Attribute.position, AX.Attribute.size])
        let current = values.point(AX.Attribute.position).flatMap { point in
            values.size(AX.Attribute.size).map { (point, $0) }
        }
        // A fixed-size window is never asked: it would only refuse, and every call waits for it.
        let sameSize =
            fixedSize.contains(window)
            ? true
            : current.map { Self.isClose($0.1.width, size.width) && Self.isClose($0.1.height, size.height) }
        let samePoint = current.map { Self.isClose($0.0.x, origin.x) && Self.isClose($0.0.y, origin.y) }
        if sameSize != true {
            _ = element.setSize(size)
        }
        if samePoint != true {
            try check(element.setPoint(origin), window, "set position")
        }
        // A window with a fixed size (Calculator) refuses the size: still a move, not a failure.
        // The frame read back below tells the reconciler what the window accepted. If the app
        // does not let the size be set at all, it is not asked again; a size refused for another
        // reason (an animation) is.
        var resized = true
        if sameSize != true {
            let error = element.setSize(size)
            if error == .invalidUIElement { try check(error, window, "set size") }
            resized = error == .success
            if !resized, !element.isSettable(AX.Attribute.size) {
                fixedSize.insert(window)
                logger.info("\(window, privacy: .public) has a fixed size: only moving it from now on")
            }
        }
        guard let point = element.point, var actual = element.size else {
            throw .operationFailed(window, reason: "could not read the frame back")
        }
        // Moved to another display, a window can still be limited to the old display's size
        // until macOS has moved it over: one more try usually lands on the requested size.
        if sameSize != true, resized,
            !Self.isClose(actual.width, size.width) || !Self.isClose(actual.height, size.height)
        {
            _ = element.setSize(size)
            actual = element.size ?? actual
        }
        return Rect(x: point.x, y: point.y, width: actual.width, height: actual.height)
    }

    private static func isClose(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.5 }

    func mouseLocation() -> Point {
        // Global coordinates with the origin top-left of the main display, like AX.
        let location = CGEvent(source: nil)?.location ?? .zero
        return Point(x: location.x, y: location.y)
    }

    func moveMouse(to point: Point) {
        CGWarpMouseCursorPosition(CGPoint(x: point.x, y: point.y))
        // Warping detaches the pointer from the mouse for a moment; attach it again.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    func focus(_ window: WindowID) throws(WindowSystemError) {
        let element = try windowElement(window)
        guard let pid = windowElements[window]?.pid,
            let app = NSRunningApplication(processIdentifier: pid)
        else { throw .windowNotFound(window) }
        _ = element.set(AX.Attribute.main, kCFBooleanTrue)
        try check(element.perform(AX.Action.raise), window, "raise")
        app.activate()
    }

    /// Press the window's close button, like the user clicking it.
    func close(_ window: WindowID) throws(WindowSystemError) {
        let element = try windowElement(window)
        guard let button = element.element(AX.Attribute.closeButton) else {
            throw .operationFailed(window, reason: "no close button")
        }
        try check(button.perform(AX.Action.press), window, "close")
    }

    func setNativeFullscreen(_ window: WindowID, _ on: Bool) throws(WindowSystemError) {
        let element = try windowElement(window)
        try check(
            element.set(AX.Attribute.fullScreen, (on ? kCFBooleanTrue : kCFBooleanFalse) as CFBoolean),
            window,
            "fullscreen")
    }

    func hiddenApps() -> Set<ProcessID> {
        Set(regularApps().filter(\.isHidden).map(\.processIdentifier))
    }

    func unhide(_ app: ProcessID) {
        NSRunningApplication(processIdentifier: app)?.unhide()
    }

    func quit(_ app: ProcessID) {
        NSRunningApplication(processIdentifier: app)?.terminate()
    }

    func setMinimized(_ window: WindowID, _ minimized: Bool) throws(WindowSystemError) {
        let element = try windowElement(window)
        try check(
            element.set(AX.Attribute.minimized, minimized ? kCFBooleanTrue : kCFBooleanFalse), window,
            "minimize")
    }

    // MARK: - Private

    private func regularApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && !app.isTerminated
                && app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
    }

    private func element(for pid: pid_t) -> AXUIElement {
        if let cached = appElements[pid] { return cached }
        let element = AXUIElement.application(pid)
        appElements[pid] = element
        return element
    }

    private func windowElement(_ window: WindowID) throws(WindowSystemError) -> AXUIElement {
        if windowElements[window] == nil {
            _ = windows()  // the window may be new since the last refresh
        }
        guard let element = windowElements[window]?.element else { throw .windowNotFound(window) }
        return element
    }

    private func check(_ error: AXError, _ window: WindowID, _ operation: String) throws(WindowSystemError) {
        switch error {
        case .success:
            return
        case .invalidUIElement:
            windowElements[window] = nil
            throw .windowNotFound(window)
        default:
            logger.error(
                "\(operation, privacy: .public) failed for \(window, privacy: .public): AXError \(error.rawValue)"
            )
            throw .operationFailed(window, reason: "\(operation): AXError \(error.rawValue)")
        }
    }
}

/// Conversions between AppKit screen coordinates (origin bottom-left of the primary display,
/// y up) and Accessibility coordinates (origin top-left of the primary display, y down).
enum ScreenGeometry {
    @MainActor
    static func axRect(fromAppKit rect: CGRect) -> Rect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return Rect(
            x: rect.minX,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}

/// Listings handed from the apps' worker threads to the main thread.
private final class ListingInbox: @unchecked Sendable {
    // @unchecked: every access holds `lock`.
    private let lock = NSLock()
    private var listings: [pid_t: AppWorker.Listing] = [:]

    func put(_ pid: pid_t, _ listing: AppWorker.Listing) {
        lock.withLock { listings[pid] = listing }
    }

    func take() -> [pid_t: AppWorker.Listing] {
        lock.withLock {
            defer { listings = [:] }
            return listings
        }
    }
}

extension Duration {
    /// In seconds, for Dispatch.
    fileprivate var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
