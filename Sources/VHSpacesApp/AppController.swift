import AppKit
import ApplicationServices
import Carbon
import Foundation
import OSLog
import VHSpacesCore

/// The menu bar app: observes windows and keeps them tiled.
///
/// It manages windows while it is enabled (menu or `vhspaces enable/disable`) and has the
/// Accessibility permission. Without the permission it waits, polls, and starts on its own once
/// the user grants it. With an allowlist (`--allow` or `VHSPACES_ALLOW`, for development) it only
/// touches those apps.
///
/// Safety: whenever it stops managing windows (Disable, Quit, SIGTERM, SIGINT, SIGHUP, the panic
/// hotkey, a crash), every managed window that is off screen is brought back.
@MainActor
final class AppController: AppControl {
    struct Options {
        /// Bundle IDs to manage; empty means every app.
        var allow: Set<String> = []
        var dryRun = false
        var gaps = Gaps(inner: 8, outer: 8)
        /// Set when a crashed VHSpaces started this process to restore its windows.
        var afterSignal: Int32?
        /// Options given on the command line or in `VHSPACES_ALLOW`: they win over the config.
        var explicit: Set<String> = []

        /// `[--allow a,b] [--dry-run] [--gaps N] [--after-signal N]`; nil on unknown arguments.
        static func parse(_ arguments: [String]) -> Options? {
            var options = Options()
            options.allow = Set(
                (ProcessInfo.processInfo.environment["VHSPACES_ALLOW"] ?? "")
                    .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty })
            if !options.allow.isEmpty { options.explicit.insert("allow") }
            var rest = arguments[...]
            while let argument = rest.popFirst() {
                switch argument {
                case "--allow":
                    options.allow.formUnion(
                        (rest.popFirst() ?? "").split(separator: ",").map(String.init))
                    options.explicit.insert("allow")
                case "--dry-run":
                    options.dryRun = true
                    options.explicit.insert("dry-run")
                case "--gaps":
                    let value = Double(rest.popFirst() ?? "") ?? 8
                    options.gaps = Gaps(inner: value, outer: value)
                    options.explicit.insert("gaps")
                case "--after-signal":
                    options.afterSignal = rest.popFirst().flatMap { Int32($0) }
                default:
                    return nil
                }
            }
            return options
        }

        /// Arguments that make another process manage the same windows the same way.
        var forwarded: [String] {
            (allow.isEmpty ? [] : ["--allow", allow.sorted().joined(separator: ",")])
                + (dryRun ? ["--dry-run"] : [])
        }

        /// The config's settings, except those given explicitly.
        func applying(_ config: Config) -> Options {
            var options = self
            if !explicit.contains("gaps") { options.gaps = config.gaps }
            return options
        }

        func manages(_ window: WindowInfo) -> Bool {
            allow.isEmpty || window.app.bundleID.map(allow.contains) ?? false
        }
    }

    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "reconcile")
    /// As given on the command line.
    private let commandLine: Options
    /// In effect: the command line over the config file.
    private var options: Options
    private let configFile = ConfigFile()
    private var currentConfig = Config.defaults
    private(set) var configStatus: ConfigStatus
    private let workers: AppWorkers
    private let system: AccessibilityWindowSystem
    private let reconciler: Reconciler
    private let commands: CommandHandler
    private var server: IPCServer?
    private lazy var observer = WindowEventObserver(workers: workers) { [weak self] event in
        self?.system.onEvent?(event)
    }
    private lazy var menu = StatusMenu(controller: self)
    private var nowScheduled = false
    private var settleTask: Task<Void, Never>?
    /// A `.settle` reconcile is waiting to run.
    private var settlePending = false
    private var trustTimer: Timer?
    /// Watches clicks in other apps: a click on a display makes its workspace the current one.
    private var clickMonitor: Any?
    private var signalSources: [DispatchSourceSignal] = []
    private var terminationToken: (any NSObjectProtocol)?
    private var panicHotKey: HotKey?
    private lazy var hotKeys = HotKeyBindings { [weak self] command in
        self?.commands.execute(command) ?? .failure("VHSpaces is quitting")
    }
    private var started = false
    private var crashGuardInstalled = false
    private var trustChecked = false

    private(set) var isEnabled = true
    private(set) var isTrusted = false
    /// Managing windows right now.
    var isActive: Bool { isEnabled && isTrusted }
    /// Every display's workspace, left to right, the current one marked.
    var displayStatus: [DisplayStatus] { reconciler.status }
    /// The workspaces for the menu, with their apps.
    var workspaceList: [WorkspaceEntry] { reconciler.workspaceList }

    /// What `workspace <name>` does: from the menu.
    func showWorkspace(_ name: String) {
        guard let name = WorkspaceName(validating: name) else { return }
        _ = commands.execute(.workspace(name))
    }
    var allowlist: [String] { options.allow.sorted() }

    /// How long moves and resizes must pause before VHSpaces snaps windows back.

    init(options: Options) {
        commandLine = options
        self.options = options
        configStatus = ConfigStatus(path: configFile.path, exists: false)
        let workers = AppWorkers()
        self.workers = workers
        system = AccessibilityWindowSystem(workers: workers)
        reconciler = Reconciler(
            system: system,
            workspace: Workspace(name: "1"),
            gaps: options.gaps,
            shouldManage: options.manages
        )
        reconciler.dryRun = options.dryRun
        reconciler.onWriteFailure = { window, error in
            Self.commandLogger.error(
                "could not set the frame of \(window, privacy: .public): \(String(describing: error), privacy: .public)"
            )
        }
        commands = CommandHandler(
            reconciler: reconciler,
            settings: RuntimeSettings(
                trusted: false, allowlist: options.allow.sorted(), dryRun: options.dryRun))
        commands.control = self
        commands.runner = processRunner
        commands.onCommand = { command, took in
            switch command {
            case .debugState, .listWindows, .queryWindows, .listWorkspaces, .listMonitors, .ping:
                return  // the checker asks these all the time
            default:
                let ms = Double(took.components.seconds) * 1000 + Double(took.components.attoseconds) / 1e15
                Self.commandLogger.notice(
                    "command \(command.name, privacy: .public) took=\(String(format: "%.1f", ms), privacy: .public)ms"
                )
            }
        }
    }

    private static let commandLogger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "reconcile")

    private let processRunner = ProcessRunner()

    /// The startup commands wait for the launch to finish: only then is it known whether this is
    /// a launch at login.
    private var startupCommandsPending = false
    private var launched = false

    private func runStartupCommandsWhenLaunched() {
        guard launched, startupCommandsPending else { return }
        startupCommandsPending = false
        if LoginLaunch.isLoginLaunch { logger.notice("started at login") }
        commands.runStartupCommands(
            (LoginLaunch.isLoginLaunch ? currentConfig.loginCommands : []) + currentConfig.startupCommands)
    }

    func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        LoginLaunch.watch { [weak self] in
            self?.launched = true
            self?.runStartupCommandsWhenLaunched()
        }

        loadConfig()
        reconciler.requestReconcile = { [weak self] urgency in self?.schedule(urgency) }
        reconciler.onReconcile = { [weak self] result in self?.report(result) }
        reconciler.onStatusChange = { [weak self] _ in self?.menu.update() }
        // Hooks run after the change that caused them, never inside a reconcile or a command.
        reconciler.onHookEvent = { [weak self] in
            DispatchQueue.main.async { self?.commands.runHooks() }
        }
        let allow = options.allow.isEmpty ? "every app" : options.allow.sorted().joined(separator: ",")
        logger.notice(
            "\(VHSpacesInfo.versionLine, privacy: .public) starting: manages \(allow, privacy: .public) dryRun=\(self.options.dryRun, privacy: .public)"
        )
        startServer()
        restoreOnQuit()
        handleSignals()
        registerPanicHotKey()
        menu.install()
        watchClicks()
        checkTrust()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in
                self?.checkTrust()
                if self?.configFile.hasChanged == true { _ = self?.reloadConfig() }
            }
        }
        app.run()
        exit(0)
    }

    // MARK: - State

    /// The Accessibility permission can be granted or revoked at any time in System Settings.
    /// Without it nothing works, so VHSpaces waits and starts as soon as it is granted.
    private func checkTrust() {
        let trusted = AXIsProcessTrusted()
        guard trusted != isTrusted || !trustChecked else { return }
        trustChecked = true
        isTrusted = trusted
        commands.settings.trusted = trusted
        logger.notice("accessibility permission \(trusted ? "granted" : "missing", privacy: .public)")
        update()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        logger.notice("\(enabled ? "enabled" : "disabled", privacy: .public)")
        update()
    }

    var keybindings: KeybindingStatus { hotKeys.status }

    /// The binding mode whose keys are registered: `main`, or one `mode <name>` switched to.
    private(set) var mode = "main"

    private var modeBindings: [Keybinding] {
        mode == "main" ? currentConfig.bindings : currentConfig.modes[mode] ?? currentConfig.bindings
    }

    func setMode(_ name: String) -> Bool {
        guard name == "main" || currentConfig.modes[name] != nil else { return false }
        mode = name
        // Later in this run loop turn: the key that asked may still be running its commands.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hotKeys.isRegistered, self.hotKeys.status.mode != self.mode else { return }
            self.hotKeys.register(self.modeBindings, mode: self.mode)
            self.menu.update()
        }
        return true
    }

    // MARK: - Config

    var config: ConfigStatus { configStatus }

    var launchAtLogin: String { LoginItem.status }

    func reloadConfig() -> ConfigStatus {
        loadConfig()
        if started, !reconciler.isPaused {
            reconciler.reconcile()
        }
        menu.update()
        return configStatus
    }

    /// Read the config file and apply it; on an error keep the current settings.
    private func loadConfig() {
        let (loaded, status) = configFile.load()
        configStatus = status
        guard let loaded else { return }
        let previous = options
        currentConfig = loaded
        options = commandLine.applying(loaded)
        reconciler.gaps = options.gaps
        // --gaps on the command line wins over every gap in the config.
        reconciler.gapOverrides = commandLine.explicit.contains("gaps") ? [] : loaded.gapOverrides
        reconciler.accordionPadding = loaded.accordionPadding
        reconciler.mouseFollowsFocus = loaded.mouseFollowsFocus
        reconciler.pins = loaded.pins
        reconciler.unhidesHiddenApps = loaded.unhidesHiddenApps
        commands.setHooks(
            workspaceChange: loaded.workspaceChangeProgram, focusChange: loaded.focusChangeCommands,
            modeChange: loaded.modeChangeCommands)
        reconciler.newWorkspaceAccordion = loaded.newWorkspaceAccordion
        reconciler.newWorkspaceOrientation = loaded.newWorkspaceOrientation
        reconciler.shouldManage = options.manages
        reconciler.dryRun = options.dryRun
        reconciler.rule = loaded.rule(for:on:)
        reconciler.setFixed(loaded.workspaces)
        if let startAtLogin = loaded.startAtLogin, startAtLogin != LoginItem.isEnabled,
            !LoginItem.needsApproval
        {
            LoginItem.set(startAtLogin)
        }
        commands.settings.allowlist = options.allow.sorted()
        commands.settings.dryRun = options.dryRun
        if previous.forwarded != options.forwarded || !crashGuardInstalled {
            // A crash must restore the same apps' windows, so the restore process gets the new
            // allowlist and dry-run setting.
            CrashGuard.install(options: options.forwarded)
            crashGuardInstalled = true
        }
        mode = "main"
        if hotKeys.isRegistered {
            hotKeys.register(loaded.bindings, mode: mode)
        }
    }

    func restoreWindows() -> RescueResult {
        let result = system.waitingForEveryApp {
            WindowRescue.run(system, including: options.manages, dryRun: options.dryRun)
        }
        logger.notice(
            "restore: \(result.moved.count) windows back on screen, \(result.failures.count) failed")
        return result
    }

    /// Start, pause or resume managing windows to match `isActive`.
    private func update() {
        if isActive {
            if started {
                reconciler.resume()
            } else {
                started = true
                observer.start()
                reconciler.start()
                startupCommandsPending = true
                runStartupCommandsWhenLaunched()
            }
            if !hotKeys.isRegistered { hotKeys.register(modeBindings, mode: mode) }
        } else if started, !reconciler.isPaused {
            hotKeys.unregister()
            settleTask?.cancel()
            reconciler.pause()
            if isTrusted {
                _ = restoreWindows()
            }
        }
        menu.update()
    }

    // MARK: - Safety

    /// `ctrl-alt-cmd-esc`: bring every window back and quit, whatever state VHSpaces is in.
    private func registerPanicHotKey() {
        let keys = Keybinding.panic
        panicHotKey = HotKey(
            keyCode: keys.keyCode, modifiers: HotKeyBindings.carbonFlags(keys.modifiers),
            name: "panic \(keys)"
        ) { [weak self] in
            self?.logger.notice("panic hotkey: restoring windows and quitting")
            NSApplication.shared.terminate(nil)
        }
    }

    /// Every way out of `NSApplication.run` that runs code (Quit, the signals below, the panic
    /// hotkey) goes through `terminate`, which posts this notification before exiting.
    private func restoreOnQuit() {
        terminationToken = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutDown() }
        }
    }

    private func shutDown() {
        reconciler.requestReconcile = nil
        settleTask?.cancel()
        if AXIsProcessTrusted() {
            let result = system.waitingForEveryApp {
                WindowRescue.run(system, including: options.manages, dryRun: options.dryRun)
            }
            logger.notice("quit: restored \(result.moved.count) windows, \(result.failures.count) failed")
        }
        server?.stop()
        Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ipc").notice("IPC: socket removed")
    }

    /// `--restore-windows`: bring the managed windows back on screen and exit. A crashed
    /// VHSpaces turns into this (see CrashGuard); it also works by hand after `kill -9`.
    static func restoreWindows(options: Options) -> Never {
        let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "reconcile")
        if let signal = options.afterSignal {
            logger.error("VHSpaces stopped on signal \(signal); restoring windows")
        }
        let result = WindowRescue.run(
            AccessibilityWindowSystem(), including: options.manages, dryRun: options.dryRun)
        for (window, frame) in result.moved.sorted(by: { $0.key < $1.key }) {
            logger.notice("restore: \(window, privacy: .public) → \(frame, privacy: .public)")
        }
        logger.notice(
            "restore: \(result.moved.count) windows back on screen, \(result.failures.count) failed"
        )
        exit(result.failures.isEmpty ? 0 : 1)
    }

    // MARK: - IPC

    /// Answer `vhspaces` CLI requests, also while the permission is missing (so the CLI can say
    /// so). A second instance would fight this one over every window, so if another VHSpaces
    /// already answers on the socket, quit instead.
    private func startServer() {
        let commands = commands
        let ipc = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ipc")
        let server = IPCServer { request in await commands.handle(request) }
        server.onSubscribersChanged = { count in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    commands.subscribed = count > 0
                    ipc.info("IPC: \(count) subscriber\(count == 1 ? "" : "s")")
                }
            }
        }
        commands.onPublish = { [weak server] event, payload in server?.publish(event, payload) }
        do {
            try server.start()
        } catch {
            ipc.error("IPC: \(error.description, privacy: .public); quitting")
            exit(error == .alreadyRunning(path: server.path) ? 75 : 71)
        }
        ipc.notice("IPC: listening on \(server.path, privacy: .public)")
        self.server = server
    }

    // MARK: - Scheduling

    /// `.now` runs once on the next main actor turn, however many events arrive before it.
    /// `.settle` waits until moves and resizes pause: long while the left mouse button is down.
    private func schedule(_ urgency: ReconcileUrgency, mouseButtonDown: Bool? = nil) {
        switch urgency {
        case .now:
            guard !nowScheduled else { return }
            nowScheduled = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                nowScheduled = false
                reconciler.reconcileIfNeeded()
            }
        case .settle:
            settleTask?.cancel()
            let settleDelay = ReconcileUrgency.settleDelay(
                mouseButtonDown: mouseButtonDown ?? (NSEvent.pressedMouseButtons & 1 != 0))
            settlePending = true
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: settleDelay)
                // Still held: the user drags or resizes and holds still. Never pull the window
                // from under the cursor; it snaps back when they let go (mouse-up re-arms this).
                while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 {
                    try? await Task.sleep(for: settleDelay)
                }
                guard !Task.isCancelled, let self else { return }
                settlePending = false
                reconciler.reconcileIfNeeded()
            }
        }
    }

    // MARK: - Clicks

    /// A click on a window that already has focus, or on the desktop, sends no window event, so
    /// mouse-up events tell which display the user is working on.
    private func watchClicks() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                let location = NSEvent.mouseLocation
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                reconciler.click(at: Point(x: location.x, y: primaryHeight - location.y))
                // The end of a drag: snap the window back now, not after the long wait.
                if settlePending { schedule(.settle, mouseButtonDown: false) }
            }
        }
    }

    // MARK: - Reporting

    private func report(_ result: ReconcileResult) {
        let added = result.added.map(\.description).joined(separator: " ")
        let removed = result.removed.map(\.description).joined(separator: " ")
        let ms = { (duration: Duration) in
            Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        }
        let latency = result.latency.map { String(format: "%.1f", ms($0)) } ?? "-"
        let took = String(format: "%.1f", ms(result.duration))
        let listing = String(format: "%.1f", ms(result.listing))
        let writing = String(format: "%.1f", ms(result.writing))
        logger.notice(
            "\(result.quick ? "layout after" : "reconcile", privacy: .public) #\(self.reconciler.reconcileCount): workspace \(self.reconciler.workspace.name, privacy: .public) \(self.reconciler.workspace.notation, privacy: .public) added=[\(added, privacy: .public)] removed=[\(removed, privacy: .public)] writes=\(result.writes.count) failures=\(result.failures.count) latency=\(latency, privacy: .public)ms took=\(took, privacy: .public)ms listing=\(listing, privacy: .public)ms writing=\(writing, privacy: .public)ms"
        )
    }

    // MARK: - Signals

    private func handleSignals() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.logger.notice("signal \(sig): quitting")
                    NSApplication.shared.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
