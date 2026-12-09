import ApplicationServices
import Foundation
import VHSpacesCore

/// One app's own thread. Every Accessibility call waits for the app it asks, a launching or busy
/// one for hundreds of milliseconds, so the calls to an app run here, one after another, never on
/// the main thread; their results go to the main thread. The thread has its own run loop, where
/// the app's observer delivers the app's notifications.
final class AppWorker: Sendable {
    let pid: pid_t

    /// A notification from the app: its name and the window it is about, read on the worker.
    struct Notice: Sendable {
        let name: String
        let window: WindowNumber?
    }
    typealias WindowNumber = CGWindowID

    enum Registration: Sendable {
        case observing
        case failed(String)
    }

    /// The app's windows as one listing found them, with their elements for later calls.
    struct Listing: Sendable {
        let windows: [WindowInfo]
        let elements: [WindowID: AXHandle]
        /// The app did not answer in time (`kAXErrorCannotComplete`).
        let timedOut: Bool
        let took: Duration
        /// Windows listed before that still exist but are on another Space now (native
        /// fullscreen): Accessibility lists only the windows of the Space shown. Their elements
        /// are in `elements`, so they can still be focused.
        var elsewhere: Set<WindowID> = []
        /// Those windows as they can be read, for restoring windows on quit.
        var elsewhereWindows: [WindowInfo] = []
    }

    private let loop: LoopRef
    private let state: State

    /// Starts the thread; `deliver` is called on it with each notification of the app.
    init(pid: pid_t, deliver: @escaping @Sendable (Notice) -> Void) {
        self.pid = pid
        state = State(pid: pid, deliver: deliver)
        let started = DispatchSemaphore(value: 0)
        let loop = LoopRef()
        let thread = Thread {
            loop.value = CFRunLoopGetCurrent()
            // A run loop without input returns at once: a port keeps this one waiting for work.
            RunLoop.current.add(NSMachPort(), forMode: .default)
            started.signal()
            CFRunLoopRun()
        }
        thread.name = "AppWorker \(pid)"
        thread.qualityOfService = .userInitiated
        thread.start()
        started.wait()
        self.loop = loop
    }

    /// Runs `work` on the app's thread, after the work queued before it.
    func run(_ work: @escaping @Sendable () -> Void) {
        guard let loop = loop.value else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(loop)
    }

    /// Registers for the app's notifications and its windows', then calls `done` on the thread.
    func observe(_ done: @escaping @Sendable (Registration) -> Void) {
        let state = state
        run { done(state.register()) }
    }

    /// Lists the app's windows on its thread, then calls `done` there.
    func list(_ app: AppInfo, _ done: @escaping @Sendable (Listing) -> Void) {
        let state = state
        run { done(state.list(app)) }
    }

    /// Stops listening and ends the thread once the work queued before has run.
    func stop() {
        let state = state
        run {
            state.unregister()
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
    }

    /// The run loop of the thread, set once before `init` returns (the semaphore orders it).
    /// `CFRunLoopPerformBlock` and `CFRunLoopWakeUp` may be called from any thread.
    private final class LoopRef: @unchecked Sendable {
        var value: CFRunLoop?
    }

    /// What the worker keeps about its app. Only touched on the worker's thread, inside `run`
    /// and the observer's callback, which the worker's run loop delivers.
    private final class State: @unchecked Sendable {
        let pid: pid_t
        let deliver: @Sendable (Notice) -> Void
        let app: AXUIElement
        var observer: AXObserver?
        /// Every window of the last listing, those on another Space included.
        private var lastListed: [WindowID: AXUIElement] = [:]

        static let appNotifications = [
            "AXWindowCreated", "AXFocusedWindowChanged", "AXWindowMoved", "AXWindowResized",
            "AXWindowMiniaturized", "AXWindowDeminiaturized",
        ]
        /// Some apps report a window closing or (de)minimizing only on the window itself.
        static let windowNotifications = [
            "AXUIElementDestroyed", "AXWindowMiniaturized", "AXWindowDeminiaturized",
        ]

        init(pid: pid_t, deliver: @escaping @Sendable (Notice) -> Void) {
            self.pid = pid
            self.deliver = deliver
            app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, AX.messagingTimeout)
        }

        private var refcon: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

        func register() -> Registration {
            if observer != nil { return .observing }
            var created: AXObserver?
            let status = AXObserverCreate(
                pid,
                { _, element, notification, refcon in
                    guard let refcon else { return }
                    let state = Unmanaged<State>.fromOpaque(refcon).takeUnretainedValue()
                    state.received(notification as String, element: element)
                },
                &created)
            guard status == .success, let observer = created else {
                return .failed("AXObserverCreate \(status.rawValue)")
            }
            var registered = 0
            for name in Self.appNotifications
            where AXObserverAddNotification(observer, app, name as CFString, refcon) == .success {
                registered += 1
            }
            guard registered > 0 else { return .failed("no notifications registered") }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
            self.observer = observer
            var windows: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, AX.Attribute.windows as CFString, &windows) == .success,
                let windows, CFGetTypeID(windows) == CFArrayGetTypeID()
            {
                let array = unsafeDowncast(windows, to: CFArray.self)
                for index in 0..<CFArrayGetCount(array) {
                    subscribe(unsafeBitCast(CFArrayGetValueAtIndex(array, index), to: AXUIElement.self))
                }
            }
            return .observing
        }

        func unregister() {
            guard let observer else { return }
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
            self.observer = nil
        }

        private func subscribe(_ window: AXUIElement) {
            guard let observer else { return }
            for name in Self.windowNotifications {
                _ = AXObserverAddNotification(observer, window, name as CFString, refcon)
            }
        }

        func list(_ info: AppInfo) -> Listing {
            let start = ContinuousClock.now
            let (windows, error) = app.elementsWithError(AX.Attribute.windows)
            var result: [WindowInfo] = []
            var elements: [WindowID: AXHandle] = [:]
            for window in windows {
                guard let number = windowNumber(of: window),
                    let snapshot = Self.snapshot(of: window, id: WindowID(number), app: info)
                else { continue }
                result.append(snapshot)
                elements[snapshot.id] = AXHandle(window)
            }
            let timedOut = error == .cannotComplete
            // A window listed before and missing now is closed, or on another Space: only a
            // closed one's element is invalid.
            var elsewhere: Set<WindowID> = []
            var elsewhereWindows: [WindowInfo] = []
            if !timedOut {
                for (id, element) in lastListed where elements[id] == nil && Self.exists(element) {
                    elsewhere.insert(id)
                    elements[id] = AXHandle(element)
                    if let snapshot = Self.snapshot(of: element, id: id, app: info) {
                        elsewhereWindows.append(snapshot)
                    }
                }
                lastListed = elements.mapValues(\.element)
            }
            return Listing(
                windows: result, elements: elements, timedOut: timedOut, took: start.duration(to: .now),
                elsewhere: elsewhere, elsewhereWindows: elsewhereWindows)
        }

        /// Whether the window still exists: its role can be read.
        private static func exists(_ window: AXUIElement) -> Bool {
            var role: CFTypeRef?
            return AXUIElementCopyAttributeValue(window, AX.Attribute.role as CFString, &role) == .success
        }

        private static func snapshot(of window: AXUIElement, id: WindowID, app: AppInfo) -> WindowInfo? {
            let values = window.attributes([
                AX.Attribute.role, AX.Attribute.position, AX.Attribute.size, AX.Attribute.title,
                AX.Attribute.subrole, AX.Attribute.minimized, AX.Attribute.fullScreen,
                AX.Attribute.closeButton, AX.Attribute.minimizeButton, AX.Attribute.zoomButton,
            ])
            guard values.string(AX.Attribute.role) == AX.Role.window,
                let point = values.point(AX.Attribute.position), let size = values.size(AX.Attribute.size)
            else { return nil }
            return WindowInfo(
                id: id,
                app: app,
                title: values.string(AX.Attribute.title) ?? "",
                frame: Rect(x: point.x, y: point.y, width: size.width, height: size.height),
                kind: WindowKind(
                    subrole: values.string(AX.Attribute.subrole),
                    hasTitleBarButtons: [
                        AX.Attribute.closeButton, AX.Attribute.minimizeButton, AX.Attribute.zoomButton,
                    ].contains(where: values.has)),
                isMinimized: values.bool(AX.Attribute.minimized) ?? false,
                isFullscreen: values.bool(AX.Attribute.fullScreen) ?? false
            )
        }

        fileprivate func received(_ name: String, element: AXUIElement) {
            if name == "AXWindowCreated" { subscribe(element) }
            deliver(Notice(name: name, window: windowNumber(of: element)))
        }
    }
}

/// An Accessibility element handed from an app's worker to the main thread. CF objects may be
/// retained, released and used from any thread; each call still waits for the app.
struct AXHandle: @unchecked Sendable {
    let element: AXUIElement
    init(_ element: AXUIElement) { self.element = element }
}

/// Every app's worker, shared by the observer, which registers for notifications through them,
/// and the window system, which lists windows through them.
@MainActor
final class AppWorkers {
    /// Called on the main thread with each notification of an app.
    var onNotice: ((pid_t, AppWorker.Notice) -> Void)?
    private var workers: [pid_t: AppWorker] = [:]

    func worker(for pid: pid_t) -> AppWorker {
        if let existing = workers[pid] { return existing }
        let worker = AppWorker(pid: pid) { [weak self] notice in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onNotice?(pid, notice) }
            }
        }
        workers[pid] = worker
        return worker
    }

    func existing(_ pid: pid_t) -> AppWorker? { workers[pid] }

    /// The app quit: its thread ends.
    func remove(_ pid: pid_t) {
        workers.removeValue(forKey: pid)?.stop()
    }
}
