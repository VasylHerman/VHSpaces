import Foundation

/// A command the `vhspaces` CLI sends to the app. The list drives `vhspaces --help`, and a test
/// checks that the CLI reference in the docs covers every entry.
public struct CLICommand: Hashable, Sendable {
    public var name: String
    public var usage: String
    public var summary: String

    public static let all: [CLICommand] = [
        CLICommand(
            name: "debug-state", usage: "debug-state",
            summary: "Print the window manager's state as JSON: tree, windows, frames, settings"),
        CLICommand(
            name: "list-windows", usage: "list-windows",
            summary: "Print every window VHSpaces sees as JSON, and whether it manages it"),
        CLICommand(
            name: "ping", usage: "ping",
            summary: "Check that VHSpaces is running; prints its version"),
        CLICommand(
            name: "enable", usage: "enable",
            summary: "Start managing windows again (like Enabled in the menu)"),
        CLICommand(
            name: "disable", usage: "disable",
            summary: "Stop managing windows and bring every window back on screen"),
        CLICommand(
            name: "restore-windows", usage: "restore-windows",
            summary: "Bring every managed window that is off screen back; prints how many"),
    ]
}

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

    public func handle(_ request: IPCRequest) -> IPCResponse {
        guard let command = CLICommand.all.first(where: { $0.name == request.command }) else {
            return .failure("unknown command '\(request.command)'; run `vhspaces --help`")
        }
        guard request.args.isEmpty else {
            return .failure("\(command.name) takes no arguments; usage: vhspaces \(command.usage)")
        }
        do {
            switch command.name {
            case "debug-state":
                return .success(try JSONValue(encoding: debugState()))
            case "list-windows":
                return .success(try JSONValue(encoding: windowStates()))
            case "ping":
                return .success(.string("\(VHSpacesInfo.versionLine) (pid \(getpid()))"))
            case "enable", "disable":
                guard let control else { return .failure("\(command.name) is not available") }
                control.setEnabled(command.name == "enable")
                return .success(.string(control.isEnabled ? "enabled" : "disabled"))
            case "restore-windows":
                guard let control else { return .failure("\(command.name) is not available") }
                guard settings.trusted else {
                    return .failure(
                        "VHSpaces does not have the Accessibility permission, so it cannot move windows")
                }
                let result = control.restoreWindows()
                let failed = result.failures.isEmpty ? "" : ", \(result.failures.count) failed"
                return .success(.string("restored \(result.moved.count) windows\(failed)"))
            default:
                return .failure("\(command.name) is not implemented")
            }
        } catch {
            return .failure("could not encode the result: \(error)")
        }
    }

    // MARK: - State

    public func debugState() -> DebugState {
        let system = reconciler.system
        let area = system.visibleFrame()
        let workspace = reconciler.workspace
        let targets = workspace.layout(in: area, gaps: reconciler.gaps)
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
            workspaces: [
                WorkspaceState(
                    name: workspace.name, notation: workspace.notation,
                    tree: TreeState(workspace.root, targets: targets))
            ],
            windows: windowStates(targets: targets)
        )
    }

    func windowStates(targets: [WindowID: Rect]? = nil) -> [WindowState] {
        let workspace = reconciler.workspace
        let targets =
            targets ?? workspace.layout(in: reconciler.system.visibleFrame(), gaps: reconciler.gaps)
        return reconciler.system.windows().map { window in
            WindowState(
                window, managed: workspace.contains(window.id),
                workspace: workspace.contains(window.id) ? workspace.name : nil,
                target: targets[window.id])
        }
    }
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
    public var workspaces: [WorkspaceState]
    public var windows: [WindowState]
}

public struct WorkspaceState: Hashable, Sendable, Codable {
    public var name: String
    /// Compact form of the tree, e.g. `h[1 v[2 3]]`.
    public var notation: String
    public var tree: TreeState
}

/// A node of the tree: a container (`orientation` and `children`) or a window (`window` and
/// the `frame` the layout gives it).
public struct TreeState: Hashable, Sendable, Codable {
    public var orientation: Orientation?
    public var children: [TreeState]?
    public var window: WindowID?
    public var frame: Rect?

    init(_ node: TreeNode, targets: [WindowID: Rect]) {
        if let window = node as? WindowNode {
            self.window = window.id
            frame = targets[window.id]
        } else if let container = node as? Container {
            orientation = container.orientation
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
    /// Whether it is in a workspace tree.
    public var managed: Bool
    public var workspace: String?
    /// Where the layout puts it; nil if not managed.
    public var target: Rect?

    init(_ window: WindowInfo, managed: Bool, workspace: String?, target: Rect?) {
        id = window.id
        app = window.app
        title = window.title
        kind = window.kind
        isMinimized = window.isMinimized
        isFullscreen = window.isFullscreen
        frame = window.frame
        self.managed = managed
        self.workspace = workspace
        self.target = target
    }
}
