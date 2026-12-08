import AppKit
import ApplicationServices
import OSLog
import VHSpacesCore

/// Turns Accessibility notifications and workspace notifications into `WindowSystemEvent`s.
///
/// Each app has an `AppWorker`: its thread registers for the app's notifications and reads them,
/// so the main thread never waits for an app here. The notices come back to the main thread.
@MainActor
final class WindowEventObserver {
    private let emit: (WindowSystemEvent) -> Void
    /// Called with the pid of every app that sends an Accessibility event.
    var onActivity: ((pid_t) -> Void)?
    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ax")
    /// Each app's worker thread, which makes every Accessibility call to the app.
    private var workers: [pid_t: AppWorker] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []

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

    /// Starts the app's worker, which registers for its notifications on its own thread. An app
    /// that just launched may not answer yet: retried a few times.
    private func observe(_ pid: pid_t, attempt: Int) {
        guard pid != ProcessInfo.processInfo.processIdentifier,
            NSRunningApplication(processIdentifier: pid)?.isTerminated == false
        else { return }
        let worker: AppWorker
        if let existing = workers[pid] {
            guard attempt > 0 else { return }  // already observed, or on its way
            worker = existing
        } else {
            worker = AppWorker(pid: pid) { [weak self] notice in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.received(notice, from: pid) }
                }
            }
            workers[pid] = worker
        }
        worker.observe { [weak self] outcome in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.registered(pid, outcome, worker: worker, attempt: attempt) }
            }
        }
    }

    private func registered(_ pid: pid_t, _ outcome: AppWorker.Registration, worker: AppWorker, attempt: Int)
    {
        guard workers[pid] === worker else { return }  // the app quit in the meantime
        switch outcome {
        case .failed(let reason):
            retry(pid, attempt: attempt, reason: reason)
        case .observing:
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
        guard attempt < 4, NSRunningApplication(processIdentifier: pid)?.isTerminated == false else {
            logger.notice("not observing pid \(pid): \(reason, privacy: .public)")
            stopObserving(pid)
            return
        }
        let delay = 0.25 * Double(1 << attempt)  // 0.25, 0.5, 1, 2 seconds
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            self?.observe(pid, attempt: attempt + 1)
        }
    }

    private func stopObserving(_ pid: pid_t) {
        workers.removeValue(forKey: pid)?.stop()
    }

    // MARK: - Events

    private func received(_ notice: AppWorker.Notice, from pid: pid_t) {
        guard workers[pid] != nil else { return }
        onActivity?(pid)
        let id = notice.window.map(WindowID.init)
        logger.debug(
            "\(notice.name, privacy: .public) pid \(pid) window \(id?.description ?? "-", privacy: .public)")
        switch notice.name {
        case "AXWindowCreated":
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
