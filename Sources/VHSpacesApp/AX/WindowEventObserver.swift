import AppKit
import ApplicationServices
import OSLog
import VHSpacesCore

/// Turns Accessibility notifications and workspace notifications into `WindowSystemEvent`s.
///
/// One `AXObserver` per app. App-level registrations catch new windows, focus changes, moves and
/// resizes; per-window registrations catch windows closing and (de)minimizing, which some apps
/// only report on the window itself.
@MainActor
final class WindowEventObserver {
    private let emit: (WindowSystemEvent) -> Void
    /// Called with the pid of every app that sends an Accessibility event.
    var onActivity: ((pid_t) -> Void)?
    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ax")
    private var observers: [pid_t: AXObserver] = [:]
    /// Apps whose registration runs on the background queue.
    private var registering: Set<pid_t> = []
    private let clock = ContinuousClock()
    private var workspaceTokens: [NSObjectProtocol] = []

    nonisolated private static let appNotifications = [
        "AXWindowCreated", "AXFocusedWindowChanged", "AXWindowMoved", "AXWindowResized",
        "AXWindowMiniaturized", "AXWindowDeminiaturized",
    ]
    nonisolated private static let windowNotifications = [
        "AXUIElementDestroyed", "AXWindowMiniaturized", "AXWindowDeminiaturized",
    ]

    init(emit: @escaping (WindowSystemEvent) -> Void) {
        self.emit = emit
    }

    func start() {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            observe(app.processIdentifier, attempt: 0)
        }
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ handle: @escaping @MainActor (pid_t?) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                MainActor.assumeIsolated { handle(pid) }
            }
            workspaceTokens.append(token)
        }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] pid in
            guard let self, let pid else { return }
            onActivity?(pid)
            observe(pid, attempt: 0)
            emit(.appLaunched(pid))
        }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] pid in
            guard let self, let pid else { return }
            stopObserving(pid)
            emit(.appTerminated(pid))
        }
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] pid in
            guard let self, let pid else { return }
            emit(.appActivated(pid))
        }
        on(NSWorkspace.didHideApplicationNotification) { [weak self] pid in
            guard let self, let pid else { return }
            emit(.appHidden(pid))
        }
        on(NSWorkspace.didUnhideApplicationNotification) { [weak self] pid in
            guard let self, let pid else { return }
            emit(.windowsChanged(pid))
        }
        on(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            self?.emit(.screensChanged)
        }
        let screens = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.emit(.screensChanged) }
        }
        workspaceTokens.append(screens)
    }

    // MARK: - Per app

    /// Apps that just launched may not answer yet: retry a few times.
    /// Registers for the app's notifications on a background queue: every call waits for the app,
    /// a launching one for hundreds of milliseconds, and the main thread must not. The observer's
    /// run loop source then goes on the main run loop, so notifications arrive there.
    private func observe(_ pid: pid_t, attempt: Int) {
        guard observers[pid] == nil, !registering.contains(pid),
            pid != ProcessInfo.processInfo.processIdentifier
        else { return }
        registering.insert(pid)
        let refcon = Handoff(self.refcon)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let start = ContinuousClock.now
            let outcome = Self.register(pid, refcon: refcon)
            let took = start.duration(to: .now)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.registered(pid, outcome, took: took, attempt: attempt) }
            }
        }
    }

    private enum Registration: Sendable {
        case observing(Handoff<AXObserver>)
        case failed(String)
    }

    /// Off the main thread: only the plain AX calls, no main actor state.
    nonisolated private static func register(_ pid: pid_t, refcon: Handoff<UnsafeMutableRawPointer>)
        -> Registration
    {
        var created: AXObserver?
        let status = AXObserverCreate(
            pid,
            { _, element, notification, refcon in
                // On the main thread: the run loop source is on the main run loop.
                guard let refcon else { return }
                let observer = Unmanaged<WindowEventObserver>.fromOpaque(refcon).takeUnretainedValue()
                let name = notification as String
                let element = Handoff(element)
                MainActor.assumeIsolated { observer.received(name, element: element.value) }
            },
            &created)
        guard status == .success, let observer = created else {
            return .failed("AXObserverCreate \(status.rawValue)")
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AX.messagingTimeout)
        var registered = 0
        for name in appNotifications
        where AXObserverAddNotification(observer, app, name as CFString, refcon.value) == .success {
            registered += 1
        }
        guard registered > 0 else { return .failed("no notifications registered") }
        var windows: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, AX.Attribute.windows as CFString, &windows) == .success,
            let windows, CFGetTypeID(windows) == CFArrayGetTypeID()
        {
            let array = unsafeDowncast(windows, to: CFArray.self)
            for index in 0..<CFArrayGetCount(array) {
                let element = unsafeBitCast(CFArrayGetValueAtIndex(array, index), to: AXUIElement.self)
                subscribe(window: element, observer: observer, refcon: refcon.value)
            }
        }
        return .observing(Handoff(observer))
    }

    private func registered(_ pid: pid_t, _ outcome: Registration, took: Duration, attempt: Int) {
        // Gone in the meantime: the app quit, and `stopObserving` dropped it.
        guard registering.remove(pid) != nil else { return }
        logger.debug("registered with pid \(pid) in \(took, privacy: .public)")
        switch outcome {
        case .failed(let reason):
            retry(pid, attempt: attempt, reason: reason)
        case .observing(let observer):
            guard NSRunningApplication(processIdentifier: pid)?.isTerminated == false else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer.value), .defaultMode)
            observers[pid] = observer.value
            onActivity?(pid)  // it answered: a launching app may have timed out a moment ago
            emit(.windowsChanged(pid))
        }
    }

    /// A window that was just created may still be built: its title bar buttons, which tell a
    /// document window from a panel, can come a moment later, without a notification. Look again
    /// then.
    private func lookAgain(_ pid: pid_t) {
        for delay in [0.3, 1.0] {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                self?.emit(.windowsChanged(pid))
            }
        }
    }

    private func retry(_ pid: pid_t, attempt: Int, reason: String) {
        guard attempt < 4, NSRunningApplication(processIdentifier: pid) != nil else {
            logger.notice("not observing pid \(pid): \(reason, privacy: .public)")
            return
        }
        let delay = 0.25 * Double(1 << attempt)  // 0.25, 0.5, 1, 2 seconds
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            self?.observe(pid, attempt: attempt + 1)
        }
    }

    private func stopObserving(_ pid: pid_t) {
        registering.remove(pid)
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    /// Subscribes to a new window's own notifications on a background queue, like `observe`.
    private func observeWindow(_ window: AXUIElement, observer: AXObserver) {
        let window = Handoff(window)
        let observer = Handoff(observer)
        let refcon = Handoff(self.refcon)
        DispatchQueue.global(qos: .userInitiated).async {
            Self.subscribe(window: window.value, observer: observer.value, refcon: refcon.value)
        }
    }

    nonisolated private static func subscribe(
        window: AXUIElement, observer: AXObserver, refcon: UnsafeMutableRawPointer
    ) {
        for name in windowNotifications {
            _ = AXObserverAddNotification(observer, window, name as CFString, refcon)
        }
    }

    /// Every call to an app waits for it, a launching one most: over 10 ms shows in the log, like
    /// a slow listing, so the checks count it as the app's time.
    private func logIfSlow(_ pid: pid_t, since start: ContinuousClock.Instant) {
        let took = start.duration(to: clock.now)
        guard took >= .milliseconds(10) else { return }
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
        logger.info("observe \(name, privacy: .public) took \(took, privacy: .public)")
    }

    private var refcon: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    // MARK: - Events

    private func received(_ notification: String, element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let start = clock.now
        defer { logIfSlow(pid, since: start) }
        onActivity?(pid)
        let id = element.windowID.map(WindowID.init)
        logger.debug(
            "\(notification, privacy: .public) pid \(pid) window \(id?.description ?? "-", privacy: .public)")
        switch notification {
        case "AXWindowCreated":
            if let observer = observers[pid] {
                observeWindow(element, observer: observer)
            }
            emit(id.map(WindowSystemEvent.windowCreated) ?? .windowsChanged(pid))
            lookAgain(pid)
        case "AXUIElementDestroyed":
            emit(id.map(WindowSystemEvent.windowDestroyed) ?? .windowsChanged(pid))
        case "AXFocusedWindowChanged":
            emit(id.map(WindowSystemEvent.windowFocused) ?? .windowsChanged(pid))
        case "AXWindowMoved":
            emit(id.map(WindowSystemEvent.windowMoved) ?? .windowsChanged(pid))
        case "AXWindowResized":
            emit(id.map(WindowSystemEvent.windowResized) ?? .windowsChanged(pid))
        case "AXWindowMiniaturized":
            emit(id.map(WindowSystemEvent.windowMinimized) ?? .windowsChanged(pid))
        case "AXWindowDeminiaturized":
            emit(id.map(WindowSystemEvent.windowDeminimized) ?? .windowsChanged(pid))
        default:
            emit(.windowsChanged(pid))
        }
    }
}

/// A value handed to another thread and not touched by the sender again. Used for AX and CF
/// objects (AXObserver, AXUIElement) and the observer's own pointer: CF objects may be retained,
/// released and used from any thread, and the pointer only ever reaches the main thread back.
private struct Handoff<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
