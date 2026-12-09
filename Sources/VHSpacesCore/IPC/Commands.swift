import Foundation

/// What `debug-state` reports about the app beyond the tree and windows.
public struct RuntimeSettings: Hashable, Sendable {
    /// Whether the app has the Accessibility permission.
    public var trusted: Bool
    /// Bundle IDs of the apps VHSpaces manages; empty means every app.
    public var allowlist: [String]
    public var dryRun: Bool

    public init(trusted: Bool, allowlist: [String], dryRun: Bool) {
        self.trusted = trusted
        self.allowlist = allowlist
        self.dryRun = dryRun
    }
}

/// What the app does for the commands that change its state. The menu bar calls the same.
@MainActor
public protocol AppControl: AnyObject {
    /// The user's choice (menu or CLI); VHSpaces manages windows when enabled and trusted.
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool)
    func restoreWindows() -> RescueResult
    /// The hotkeys registered right now, and the ones another app had taken.
    var keybindings: KeybindingStatus { get }
    var config: ConfigStatus { get }
    /// Launch at login: `enabled`, `requiresApproval`, `notRegistered` or `notFound`.
    var launchAtLogin: String { get }
    /// Read the config file again; on an error the previous settings stay.
    func reloadConfig() -> ConfigStatus
    /// The binding mode whose keys are on: `main` or a `[mode.<name>.binding]` of the config.
    var mode: String { get }
    /// Switch the keys to those of a binding mode; false if the config has no such mode.
    func setMode(_ name: String) -> Bool
}

/// `config` in `debug-state`.
public struct ConfigStatus: Hashable, Sendable, Codable {
    public var path: String
    /// Whether the file exists; without it VHSpaces uses the defaults.
    public var exists: Bool
    /// Why the file could not be used, e.g. `line 3: unknown setting …`; the previous settings stay.
    public var error: String?
    /// Settings in the file that VHSpaces does not support yet and leaves alone.
    public var ignored: [String]

    public init(path: String, exists: Bool, error: String? = nil, ignored: [String] = []) {
        self.path = path
        self.exists = exists
        self.error = error
        self.ignored = ignored
    }
}

/// `keybindings` in `debug-state`.
public struct KeybindingStatus: Hashable, Sendable, Codable {
    /// Keys → command, e.g. `alt-h` → `focus left`.
    public var registered: [String: String]
    /// Keys another app had registered first.
    public var failed: [String]
    /// The binding mode whose keys these are: `main`, or one that `mode <name>` switched to.
    public var mode: String

    public init(registered: [String: String] = [:], failed: [String] = [], mode: String = "main") {
        self.registered = registered
        self.failed = failed
        self.mode = mode
    }
}

/// Starts programs for `exec-and-forget` and `exec-on-workspace-change`. The app runs real
/// processes; tests record what would run.
@MainActor
public protocol ProgramRunner: AnyObject {
    /// Start `arguments[0]` with the rest as its arguments and `environment` added to the app's
    /// own, without waiting. With a `timeout`, it is stopped if it is still running by then.
    func run(_ arguments: [String], environment: [String: String], timeout: Duration?)
}

/// Answers IPC requests from the reconciler's state.
@MainActor
public final class CommandHandler {
    public let reconciler: Reconciler
    public var settings: RuntimeSettings
    public weak var control: (any AppControl)?

    public init(reconciler: Reconciler, settings: RuntimeSettings) {
        self.reconciler = reconciler
        self.settings = settings
    }

    // MARK: - Hooks

    public weak var runner: (any ProgramRunner)?
    /// `exec-on-workspace-change`: a program and its arguments; empty for none.
    public private(set) var workspaceChangeProgram: [String] = []
    /// `on-focus-changed`: commands run when another window gets focus.
    public private(set) var focusChangeCommands: [Command] = []
    /// `on-mode-changed`: commands run when the `mode` command switches the binding mode.
    public private(set) var modeChangeCommands: [Command] = []
    /// Hands an event to the `subscribe` connections; set by the app.
    public var onPublish: ((SubscriptionEvent, JSONValue) -> Void)?
    /// Whether any `subscribe` connection is open: the reconciler then collects events too.
    public var subscribed = false {
        didSet { updateHookQueue() }
    }
    /// True while the mode commands run: a `mode` among them does not run them again.
    private var runningModeCommands = false
    /// A hanging `exec-on-workspace-change` program is stopped after this long.
    public static let hookTimeout: Duration = .seconds(10)

    /// Set the hooks from the config; the reconciler collects events only while there are any.
    public func setHooks(workspaceChange: [String], focusChange: [Command], modeChange: [Command] = []) {
        workspaceChangeProgram = workspaceChange
        focusChangeCommands = focusChange
        modeChangeCommands = modeChange
        updateHookQueue()
    }

    private func updateHookQueue() {
        reconciler.queuesHooks = subscribed || !workspaceChangeProgram.isEmpty || !focusChangeCommands.isEmpty
        if !reconciler.queuesHooks { _ = reconciler.takeHookEvents() }
    }

    /// Run the hooks for what happened since the last call: the program once per workspace
    /// change, the focus commands once however often focus changed.
    public func runHooks() {
        let events = reconciler.takeHookEvents()
        var focusChanged = false
        var focused: WindowID?
        for event in events {
            switch event {
            case .workspaceChanged(let from, let to):
                onPublish?(.workspaceChanged, workspaceEvent(from: from, to: to))
                guard !workspaceChangeProgram.isEmpty else { continue }
                runner?.run(
                    workspaceChangeProgram,
                    environment: ["VHSPACES_FOCUSED_WORKSPACE": to, "VHSPACES_PREV_WORKSPACE": from],
                    timeout: Self.hookTimeout)
            case .focusChanged(let window):
                focusChanged = true
                focused = window
            }
        }
        if focusChanged { onPublish?(.focusChanged, focusEvent(focused)) }
        if focusChanged, !focusChangeCommands.isEmpty {
            for command in focusChangeCommands { _ = execute(command) }
        }
    }

    /// `after-startup-command`: once, when VHSpaces starts managing windows.
    public func runStartupCommands(_ commands: [Command]) {
        for command in commands { _ = execute(command) }
    }

    public func handle(_ request: IPCRequest) -> IPCResponse {
        do throws(CommandError) {
            return execute(try Command.parse(words: [request.command] + request.args))
        } catch {
            return .failure(error.description)
        }
    }

    /// Run a command. The CLI, hotkeys and the menu all end up here.
    public func execute(_ command: Command) -> IPCResponse {
        let start = clock.now
        let display = reconciler.currentDisplay
        let response = run(command)
        reconciler.moveMouse(ifFocusLeft: display)
        onCommand?(command, start.duration(to: clock.now))
        return response
    }

    /// Called after each command with how long it took, so the app can log it.
    public var onCommand: ((Command, Duration) -> Void)?
    private let clock = ContinuousClock()

    private func run(_ command: Command) -> IPCResponse {
        if let issue = command.spec.plannedIn {
            return .failure("\(command.name) is not available yet; it is planned in #\(issue)")
        }
        do {
            switch command {
            case .debugState:
                return .success(try JSONValue(encoding: debugState()))
            case .listWindows:
                return .success(try JSONValue(encoding: windowStates()))
            case .queryWindows, .listWorkspaces, .listMonitors:
                return query(command) ?? .failure("\(command.name) is not available")
            case .subscribe(let events):
                return .success(.array(currentState(events)))
            case .ping:
                return .success(.string("\(VHSpacesInfo.versionLine) (pid \(getpid()))"))
            case .enable, .disable:
                guard let control else { return .failure("\(command.name) is not available") }
                control.setEnabled(command == .enable)
                return .success(.string(control.isEnabled ? "enabled" : "disabled"))
            case .restoreWindows:
                guard let control else { return .failure("\(command.name) is not available") }
                guard settings.trusted else {
                    return .failure(
                        "VHSpaces does not have the Accessibility permission, so it cannot move windows")
                }
                let result = control.restoreWindows()
                let failed = result.failures.isEmpty ? "" : ", \(result.failures.count) failed"
                return .success(.string("restored \(result.moved.count) windows\(failed)"))
            case .layout(let changes):
                return changeLayout(changes)
            case .resize(let dimension, let amount):
                return resize(dimension, by: amount)
            case .runCallback(let every):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                let windows = every ? nil : reconciler.system.focusedWindowID().map { [$0] } ?? []
                let changed = reconciler.applyRules(to: windows)
                return .success(.string("rules moved \(changed) window\(changed == 1 ? "" : "s")"))
            case .balance:
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                if reconciler.workspace.balance() {
                    reconciler.layOut()
                }
                return .success()
            case .focusWithin(let direction, let boundaries, let action):
                return focus(direction, boundaries: boundaries, action: action)
            case .focus(let direction):
                return focus(direction)
            case .move(let direction):
                return move(direction)
            case .workspace(let number):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                reconciler.show(number.raw)
                return .success()
            case .workspaceBackAndForth:
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                reconciler.backAndForth()
                return .success()
            case .summonWorkspace(let number):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                reconciler.summon(number.raw)
                return .success()
            case .moveWorkspaceToMonitor(let target, let wrapAround):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                guard let index = reconciler.displayIndex(target, wrapAround: wrapAround) else {
                    return .success()  // no display there: nothing to do, like focus at the edge
                }
                reconciler.moveWorkspace(toDisplay: index)
                return .success()
            case .focusMonitor(let target, let wrapAround):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                guard let index = reconciler.displayIndex(target, wrapAround: wrapAround) else {
                    return .success()
                }
                reconciler.focusMonitor(index)
                return .success()
            case .reloadConfig:
                guard let control else { return .failure("\(command.name) is not available") }
                let status = control.reloadConfig()
                if let error = status.error {
                    return .failure("\(status.path): \(error); keeping the previous settings")
                }
                let ignored =
                    status.ignored.isEmpty
                    ? ""
                    : "\nnot supported yet, ignored:\n"
                        + status.ignored.map { "  \($0)" }.joined(separator: "\n")
                return .success(
                    .string(
                        (status.exists ? "reloaded \(status.path)" : "no \(status.path); using the defaults")
                            + ignored))
            case .joinWith(let direction):
                let window: WindowID
                switch windowForCommand() {
                case .success(let found): window = found
                case .failure(let failure): return .failure(failure.message)
                }
                if reconciler.workspace.join(window, direction) { reconciler.layOut() }
                return .success()
            case .flattenWorkspaceTree:
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                if reconciler.workspace.flatten() { reconciler.layOut() }
                return .success()
            case .closeAllWindowsButCurrent:
                let window: WindowID
                switch windowForCommand(allowFloating: true) {
                case .success(let found): window = found
                case .failure(let failure): return .failure(failure.message)
                }
                let workspace = reconciler.workspace
                var closed = 0
                for other in workspace.windowIDs + workspace.floating where other != window {
                    if (try? reconciler.system.close(other)) != nil { closed += 1 }
                }
                return .success(.string("closed \(closed) window\(closed == 1 ? "" : "s")"))
            case .execAndForget(let text):
                guard let runner else { return .failure("\(command.name) is not available") }
                runner.run(
                    ["/bin/bash", "-c", text], environment: ["VHSPACES_MODE": control?.mode ?? "main"],
                    timeout: nil)
                return .success()
            case .workspaceStep(let next, let wrap):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                if let name = reconciler.workspaceName(after: next, wrapAround: wrap) {
                    reconciler.show(name)
                }
                return .success()
            case .moveNodeToWorkspaceStep(let next, let name, let follow, let wrap):
                let target =
                    next.flatMap { reconciler.workspaceName(after: $0, wrapAround: wrap) } ?? name?.raw
                guard let target else { return .success() }  // the end of the list
                return moveFocusedWindow(to: target, follow: follow)
            case .moveNodeToMonitor(let target, let wrap, let follow):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                guard let index = reconciler.displayIndex(target, wrapAround: wrap) else { return .success() }
                return moveFocusedWindow(to: reconciler.displays[index].workspace, follow: follow)
            case .swap(let direction):
                let window: WindowID
                switch windowForCommand() {
                case .success(let found): window = found
                case .failure(let failure): return .failure(failure.message)
                }
                let workspace = reconciler.workspace
                let frames = reconciler.layoutFrames().filter { workspace.contains($0.key) }
                if let other = Navigation.neighbour(of: window, direction, in: frames),
                    workspace.swap(window, other)
                {
                    reconciler.layOut()
                }
                return .success()
            case .fullscreen(let state, let noOuterGaps):
                switch windowForCommand(allowFloating: false) {
                case .success(let window):
                    let on = state ?? (reconciler.fullscreen[window] == nil)
                    let now = reconciler.setFullscreen(window, on, noOuterGaps: noOuterGaps)
                    return .success(.string(now ? "fullscreen" : "tiled"))
                case .failure(let failure):
                    return .failure(failure.message)
                }
            case .nativeFullscreen(let state):
                let system = reconciler.system
                let window: WindowID
                // A window in macOS fullscreen is out of the layout, but it can still be taken out.
                if !reconciler.isPaused, let focused = system.focusedWindowID(),
                    system.windows().contains(where: { $0.id == focused && $0.isFullscreen })
                {
                    window = focused
                } else {
                    switch windowForCommand(allowFloating: true) {
                    case .success(let found): window = found
                    case .failure(let failure): return .failure(failure.message)
                    }
                }
                let on = state ?? !(system.windows().first { $0.id == window }?.isFullscreen ?? false)
                do {
                    try system.setNativeFullscreen(window, on)
                } catch {
                    return .failure("could not change fullscreen of window \(window): \(error)")
                }
                return .success(.string(on ? "fullscreen" : "windowed"))
            case .close(let quitIfLast):
                let window: WindowID
                switch windowForCommand(allowFloating: true) {
                case .success(let found): window = found
                case .failure(let failure): return .failure(failure.message)
                }
                let system = reconciler.system
                let app =
                    reconciler.lastSeenWindow(window)?.app.pid
                    ?? system.windows().first { $0.id == window }?.app.pid
                do {
                    try system.close(window)
                } catch {
                    return .failure("could not close window \(window): \(error)")
                }
                if quitIfLast, let app,
                    !system.windows().contains(where: { $0.app.pid == app && $0.id != window })
                {
                    system.quit(app)
                }
                return .success()
            case .focusBackAndForth:
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                guard let previous = reconciler.previousFocus,
                    reconciler.system.windows().contains(where: { $0.id == previous })
                else { return .success() }
                return focusWindow(previous)
            case .moveMouse(let target):
                guard !reconciler.isPaused else { return .failure(Self.notManaging) }
                reconciler.moveMouse(to: target)
                return .success()
            case .mode(let name):
                guard let control else { return .failure("\(command.name) is not available") }
                let before = control.mode
                guard control.setMode(name) else {
                    return .failure("the config has no [mode.\(name).binding]")
                }
                if before != name { onPublish?(.modeChanged, modeEvent(name)) }
                if before != name, !runningModeCommands {
                    runningModeCommands = true
                    defer { runningModeCommands = false }
                    for command in modeChangeCommands { _ = execute(command) }
                }
                return .success()
            case .toggleFloating:
                switch windowForCommand(allowFloating: true) {
                case .success(let window):
                    reconciler.toggleFloating(window)
                    return .success(.string(reconciler.isFloating(window) ? "floating" : "tiled"))
                case .failure(let failure):
                    return .failure(failure.message)
                }
            case .moveNodeToWorkspace(let number):
                switch windowForCommand(allowFloating: true) {
                case .success(let window):
                    reconciler.move(window, toWorkspace: number.raw)
                    return .success()
                case .failure(let failure):
                    return .failure(failure.message)
                }
            }
        } catch {
            return .failure("could not encode the result: \(error)")
        }
    }

    // MARK: - Window commands

    /// The window the command acts on: the focused one if it is on the current workspace (tiled
    /// or floating), else the last focused tiled one there, else the window macOS focuses on
    /// another display, whose workspace then becomes the current one.
    private func targetWindow() -> WindowID? {
        let workspace = reconciler.workspace
        if let focused = reconciler.system.focusedWindowID(), workspace.holds(focused) {
            return focused
        }
        return reconciler.lastFocused.flatMap { workspace.contains($0) ? $0 : nil }
            ?? reconciler.followSystemFocus()
    }

    static let notManaging = "VHSpaces is not managing windows right now (disabled or no permission)"

    /// The window a window command acts on, or why there is none.
    /// `allowFloating` false: the command rearranges the tree, which a floating window is not in.
    private func windowForCommand(allowFloating: Bool = false) -> Result<WindowID, CommandFailure> {
        guard !reconciler.isPaused else { return .failure(CommandFailure(Self.notManaging)) }
        guard let window = targetWindow() else {
            return .failure(CommandFailure("no tiled window has focus"))
        }
        if !allowFloating, reconciler.isFloating(window) {
            return .failure(
                CommandFailure("the focused window floats; toggle-floating puts it back in the layout"))
        }
        return .success(window)
    }

    /// From a floating window, which usually overlaps the tiled ones, every direction goes back
    /// to the last focused tiled window.
    private func focus(
        _ direction: Direction, boundaries: FocusBoundaries = .allMonitorsOuterFrame,
        action: FocusBoundariesAction = .stop
    ) -> IPCResponse {
        let window: WindowID
        switch windowForCommand(allowFloating: true) {
        case .success(let found): window = found
        case .failure(let failure): return .failure(failure.message)
        }
        let workspace = reconciler.workspace
        if reconciler.isFloating(window) {
            guard let tiled = reconciler.lastFocused ?? workspace.windowIDs.first else { return .success() }
            return focusWindow(tiled)
        }
        if let next = workspace.accordionNeighbour(of: window, direction) {
            return focusWindow(next)
        }
        // Every window on screen, so focus crosses to the next display at the edge of this one.
        let allFrames = reconciler.layoutFrames()
        let workspaceFrames = allFrames.filter { workspace.contains($0.key) }
        let frames = boundaries == .workspace ? workspaceFrames : allFrames
        if let target = Navigation.neighbour(of: window, direction, in: frames) {
            return focusWindow(target)
        }
        // An empty workspace on the display that way has no window to focus: focus the display,
        // like i3 focuses an empty output; workspace commands then act there.
        if boundaries == .allMonitorsOuterFrame,
            let index = reconciler.displayIndex(.direction(direction), wrapAround: false),
            reconciler.workspace(named: reconciler.displays[index].workspace)?.hasNoWindows ?? true
        {
            reconciler.focusMonitor(index)
            return .success()
        }
        let wrapped: WindowID?
        switch action {
        case .stop: return .success()  // the edge: nothing to do, like i3
        case .fail: return .failure("no window \(direction.rawValue) of the focused one")
        case .wrapAroundTheWorkspace:
            wrapped = Navigation.wrapTarget(of: window, direction, in: workspaceFrames)
        case .wrapAroundAllMonitors: wrapped = Navigation.wrapTarget(of: window, direction, in: allFrames)
        }
        guard let wrapped else { return .success() }  // the only window
        return focusWindow(wrapped)
    }

    /// Send the focused window to workspace `name`; with `follow`, focus goes with it, showing
    /// that workspace if it is hidden.
    private func moveFocusedWindow(to name: String, follow: Bool) -> IPCResponse {
        let window: WindowID
        switch windowForCommand(allowFloating: true) {
        case .success(let found): window = found
        case .failure(let failure): return .failure(failure.message)
        }
        reconciler.move(window, toWorkspace: name, follow: follow)
        if follow, !Reconciler.sameName(reconciler.workspace.name, name) {
            reconciler.show(name)
            return focusWindow(window)
        }
        return .success()
    }

    private func focusWindow(_ target: WindowID) -> IPCResponse {
        do {
            try reconciler.system.focus(target)
            reconciler.focusing(target)
            return .success()
        } catch {
            return .failure("could not focus window \(target): \(error)")
        }
    }

    private func move(_ direction: Direction) -> IPCResponse {
        let window: WindowID
        switch windowForCommand() {
        case .success(let found): window = found
        case .failure(let failure): return .failure(failure.message)
        }
        if reconciler.workspace.move(window, direction) {
            reconciler.layOut()
            return .success()
        }
        // At the edge of its display: on to the workspace of the next display that way.
        guard let here = reconciler.display(of: reconciler.workspace) else { return .success() }
        let frames = Dictionary(
            reconciler.displays.map { ($0.workspace, $0.frame) }, uniquingKeysWith: { first, _ in first })
        if let next = Navigation.neighbour(of: here.workspace, direction, in: frames) {
            reconciler.move(window, toWorkspace: next, follow: true)
        }
        return .success()
    }

    /// The first value the window does not have yet, like `Workspace.changeLayout`; `floating`
    /// and `tiling` take it out of the tiling or put it back.
    private func changeLayout(_ changes: [LayoutChange]) -> IPCResponse {
        let window: WindowID
        switch windowForCommand(allowFloating: true) {
        case .success(let found): window = found
        case .failure(let failure): return .failure(failure.message)
        }
        let floats = reconciler.isFloating(window)
        let workspace = reconciler.workspace
        func has(_ change: LayoutChange) -> Bool {
            switch change {
            case .floating: floats
            case .tiling: !floats
            default: !floats && workspace.hasLayout(change, around: window)
            }
        }
        guard let change = changes.first(where: { !has($0) }) ?? changes.first else { return .success() }
        switch change {
        case .floating, .tiling:
            if (change == .floating) != floats { reconciler.toggleFloating(window) }
        default:
            guard !floats else {
                return .failure("the focused window floats; toggle-floating puts it back in the layout")
            }
            workspace.changeLayout([change], around: window)
            reconciler.layOut()
        }
        return .success()
    }

    private func resize(_ dimension: ResizeDimension, by amount: Int) -> IPCResponse {
        let window: WindowID
        switch windowForCommand() {
        case .success(let found): window = found
        case .failure(let failure): return .failure(failure.message)
        }
        let workspace = reconciler.workspace
        let frames = reconciler.layoutFrames()
        if workspace.resize(window, dimension, by: Double(amount), frames: frames) {
            reconciler.layOut()
        }
        return .success()
    }

    // MARK: - State

    public func debugState() -> DebugState {
        let system = reconciler.system
        let area = system.visibleFrame()
        let targets = self.targets()
        return DebugState(
            version: VHSpacesInfo.version,
            trusted: settings.trusted,
            enabled: control?.isEnabled ?? true,
            managing: settings.trusted && (control?.isEnabled ?? true),
            dryRun: settings.dryRun,
            allowlist: settings.allowlist,
            gaps: reconciler.gaps,
            visibleFrame: area,
            focusedWindow: system.focusedWindowID(),
            lastFocused: reconciler.lastFocused,
            reconcileCount: reconciler.reconcileCount,
            unresponsiveApps: system.unresponsiveApps.sorted(),
            keybindings: control?.keybindings ?? KeybindingStatus(),
            config: control?.config,
            launchAtLogin: control?.launchAtLogin,
            currentWorkspace: reconciler.workspace.name,
            displays: reconciler.displays,
            workspaces: reconciler.workspaces
                .filter { !$0.hasNoWindows || reconciler.isShown($0) || $0 === reconciler.workspace }
                .map { space in
                    WorkspaceState(
                        name: space.name, notation: space.notation,
                        tree: TreeState(space.root, targets: targets), floating: space.floating)
                },
            windows: windowStates(targets: targets)
        )
    }

    /// Where VHSpaces puts each window: its layout frame on the current workspace, the parking
    /// frame on the others. Floating and attached windows on screen have none: they are not moved.
    private func targets() -> [WindowID: Rect] {
        let system = reconciler.system
        var targets = reconciler.layoutFrames()
        let screens = system.visibleFrames()
        let shown = Set(reconciler.displays.map(\.workspace))
        for window in system.windows() where targets[window.id] == nil {
            guard let name = workspaceName(of: window.id), !shown.contains(name) else { continue }
            targets[window.id] = Parking.frame(for: window.frame.size, on: screens)
        }
        return targets
    }

    /// The workspace a window is on: tiled, floating, or an attached dialog or panel.
    private func workspaceName(of window: WindowID) -> String? {
        reconciler.workspaceOf(window)?.name ?? reconciler.attached[window]
    }

    func windowStates(targets: [WindowID: Rect]? = nil) -> [WindowState] {
        let targets = targets ?? self.targets()
        return reconciler.system.windows().map { window in
            let space = reconciler.workspaceOf(window.id)
            return WindowState(
                window, managed: space != nil, floating: space?.floating.contains(window.id) ?? false,
                workspace: workspaceName(of: window.id), target: targets[window.id])
        }
    }
}

struct CommandFailure: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

// MARK: - JSON shapes

/// `vhspaces debug-state`.
public struct DebugState: Hashable, Sendable, Codable {
    public var version: String
    public var trusted: Bool
    /// The user's choice (menu or `vhspaces enable/disable`).
    public var enabled: Bool
    /// Whether VHSpaces moves windows right now: enabled and trusted.
    public var managing: Bool
    public var dryRun: Bool
    public var allowlist: [String]
    public var gaps: Gaps
    public var visibleFrame: Rect
    public var focusedWindow: WindowID?
    public var lastFocused: WindowID?
    public var reconcileCount: Int
    public var unresponsiveApps: [ProcessID]
    public var keybindings: KeybindingStatus
    public var config: ConfigStatus?
    /// `enabled`, `requiresApproval` (turned off in System Settings), `notRegistered`, `notFound`.
    public var launchAtLogin: String?
    /// The workspace on the display with focus: commands act on it.
    public var currentWorkspace: String
    /// Every display, main first, and the workspace it shows.
    public var displays: [Display]
    /// The workspaces on screen and every workspace with windows.
    public var workspaces: [WorkspaceState]
    public var windows: [WindowState]
}

public struct WorkspaceState: Hashable, Sendable, Codable {
    public var name: String
    /// Compact form of the tree, e.g. `h[1 v[2 3]]`.
    public var notation: String
    public var tree: TreeState
    /// Windows on this workspace that are not tiled.
    public var floating: [WindowID]
}

/// A node of the tree: a container (`orientation` and `children`) or a window (`window` and
/// the `frame` the layout gives it).
public struct TreeState: Hashable, Sendable, Codable {
    public var orientation: Orientation?
    /// True for an accordion container; left out otherwise.
    public var accordion: Bool?
    public var children: [TreeState]?
    public var window: WindowID?
    public var frame: Rect?
    /// The node's share of its container relative to its siblings; left out when it is 1.
    public var weight: Double?

    init(_ node: TreeNode, targets: [WindowID: Rect]) {
        if node.weight != 1 {
            weight = (node.weight * 1000).rounded() / 1000
        }
        if let window = node as? WindowNode {
            self.window = window.id
            frame = targets[window.id]
        } else if let container = node as? Container {
            orientation = container.orientation
            accordion = container.isAccordion ? true : nil
            children = container.children.map { TreeState($0, targets: targets) }
        }
    }
}

/// A window as the window system reports it, plus what VHSpaces does with it.
public struct WindowState: Hashable, Sendable, Codable {
    public var id: WindowID
    public var app: AppInfo
    public var title: String
    public var kind: WindowKind
    public var isMinimized: Bool
    public var isFullscreen: Bool
    /// Where the window is now.
    public var frame: Rect
    /// Whether VHSpaces manages it: on a workspace, tiled or floating.
    public var managed: Bool
    /// On a workspace but not tiled: the layout never moves it.
    public var floating: Bool
    /// The workspace it is on: tiled, floating, or a dialog or panel that goes with its app.
    public var workspace: String?
    /// Where the layout puts it; nil if not managed.
    public var target: Rect?

    init(_ window: WindowInfo, managed: Bool, floating: Bool, workspace: String?, target: Rect?) {
        id = window.id
        app = window.app
        title = window.title
        kind = window.kind
        isMinimized = window.isMinimized
        isFullscreen = window.isFullscreen
        frame = window.frame
        self.managed = managed
        self.floating = floating
        self.workspace = workspace
        self.target = target
    }
}
