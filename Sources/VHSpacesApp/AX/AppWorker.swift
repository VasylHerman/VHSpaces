import ApplicationServices
import Foundation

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

        fileprivate func received(_ name: String, element: AXUIElement) {
            if name == "AXWindowCreated" { subscribe(element) }
            deliver(Notice(name: name, window: windowNumber(of: element)))
        }
    }
}
