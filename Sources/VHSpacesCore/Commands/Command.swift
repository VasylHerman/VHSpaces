// The commands VHSpaces understands, shared by the CLI, hotkeys (#13) and the config (#15).
//
// A command is a line of words, e.g. `focus left` or `layout toggle`. `Command.parse` turns it
// into a typed value with helpful errors; `description` turns it back into the same words.

public enum Direction: String, CaseIterable, Hashable, Sendable, Codable {
    case left, right, up, down
}

/// A workspace name: 1 to 16 letters, digits, `-` or `_`, such as `1` or `S`. Names are matched
/// without regard to case, like i3: `s` and `S` are the same workspace.
public struct WorkspaceName: Hashable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral,
    ExpressibleByIntegerLiteral
{
    public let raw: String

    public static let maxLength = 16

    /// Nil if `text` is not a valid name.
    public init?(validating text: String) {
        guard Self.isValid(text) else { return nil }
        raw = text
    }

    /// For literals in code and tests; use `init(validating:)` for text from users.
    public init(stringLiteral value: String) { raw = value }
    public init(integerLiteral value: Int) { raw = String(value) }

    public static func isValid(_ text: String) -> Bool {
        (1...maxLength).contains(text.count)
            && text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    public var description: String { raw }
}

/// A display named from the one with focus: by direction, or the next one left to right.
public enum DisplayTarget: Hashable, Sendable, CustomStringConvertible {
    case direction(Direction)
    case next
    case prev

    public init?(rawValue: String) {
        if rawValue == "next" {
            self = .next
        } else if rawValue == "prev" {
            self = .prev
        } else if let direction = Direction(rawValue: rawValue) {
            self = .direction(direction)
        } else {
            return nil
        }
    }

    public var description: String {
        switch self {
        case .direction(let direction): direction.rawValue
        case .next: "next"
        case .prev: "prev"
        }
    }
}

/// Where `move-mouse` puts the pointer.
public enum MouseTarget: String, CaseIterable, Hashable, Sendable {
    case monitorLazyCenter = "monitor-lazy-center"
    case windowLazyCenter = "window-lazy-center"
}

/// A value of `layout`.
public enum LayoutChange: Hashable, Sendable {
    /// Side by side (`h`, `horizontal`) or stacked (`v`, `vertical`); an accordion stays one.
    case set(Orientation)
    /// Flip the orientation.
    case toggle
    /// Windows on top of each other, each shifted a little.
    case accordion
    /// Windows side by side or stacked again, keeping the orientation.
    case tiles
    /// The focused window out of the tiling, like `toggle-floating`.
    case floating
    /// The focused window back in the tiling.
    case tiling

    public init?(word: String) {
        switch word {
        case "h", "horizontal": self = .set(.horizontal)
        case "v", "vertical": self = .set(.vertical)
        case "toggle": self = .toggle
        case "accordion": self = .accordion
        case "tiles": self = .tiles
        case "floating": self = .floating
        case "tiling": self = .tiling
        default: return nil
        }
    }

    public var word: String {
        switch self {
        case .set(.horizontal): "horizontal"
        case .set(.vertical): "vertical"
        case .toggle: "toggle"
        case .accordion: "accordion"
        case .tiles: "tiles"
        case .floating: "floating"
        case .tiling: "tiling"
        }
    }
}

/// `focus --boundaries`: where directional focus looks for the next window.
public enum FocusBoundaries: String, CaseIterable, Hashable, Sendable {
    /// The windows of the current workspace only.
    case workspace
    /// The windows of every display: focus crosses to the next display at the edge.
    case allMonitorsOuterFrame = "all-monitors-outer-frame"
}

/// `focus --boundaries-action`: what focus does with no window that way.
public enum FocusBoundariesAction: String, CaseIterable, Hashable, Sendable {
    case stop
    case fail
    case wrapAroundTheWorkspace = "wrap-around-the-workspace"
    case wrapAroundAllMonitors = "wrap-around-all-monitors"
}

public enum Command: Hashable, Sendable, CustomStringConvertible {
    case focus(Direction)
    /// `focus` with `--boundaries` or `--boundaries-action`.
    case focusWithin(Direction, boundaries: FocusBoundaries, action: FocusBoundariesAction)
    case move(Direction)
    case workspace(WorkspaceName)
    case workspaceBackAndForth
    case moveNodeToWorkspace(WorkspaceName)
    /// `--wrap-around`: `next` after the last display (`prev` before the first) goes round.
    case moveWorkspaceToMonitor(DisplayTarget, wrapAround: Bool)
    case summonWorkspace(WorkspaceName)
    case focusMonitor(DisplayTarget, wrapAround: Bool)
    /// One or more values: the container takes the first it does not match already.
    case layout([LayoutChange])
    case resize(ResizeDimension, Int)
    case balance
    /// `run-callback on-window-detected`: apply the window rules again, to the focused window or,
    /// with `--for-every-window`, to every window.
    case runCallback(forEveryWindow: Bool)
    case toggleFloating
    case joinWith(Direction)
    case flattenWorkspaceTree
    case closeAllWindowsButCurrent
    case mode(String)
    case execAndForget(String)
    case moveMouse(MouseTarget)
    /// `workspace next|prev`: the workspace after or before the current one in the list.
    case workspaceStep(next: Bool, wrapAround: Bool)
    /// `move-node-to-workspace` with `next|prev` or `--focus-follows-window`.
    case moveNodeToWorkspaceStep(next: Bool?, name: WorkspaceName?, follow: Bool, wrapAround: Bool)
    case moveNodeToMonitor(DisplayTarget, wrapAround: Bool, follow: Bool)
    case swap(Direction)
    case close(quitIfLastWindow: Bool)
    case focusBackAndForth
    /// `fullscreen [on|off] [--no-outer-gaps]`: `nil` toggles.
    case fullscreen(Bool?, noOuterGaps: Bool)
    /// `macos-native-fullscreen [on|off]`: `nil` toggles.
    case nativeFullscreen(Bool?)
    case reloadConfig
    case enable
    case disable
    case restoreWindows
    case debugState
    case listWindows
    /// `list-windows` with a filter, `--format` or `--json`.
    case queryWindows(WindowScope, QueryOutput)
    case listWorkspaces(WorkspaceQuery)
    case listMonitors(focused: Bool, QueryOutput)
    case ping
    /// `subscribe <event>...`: from the CLI only; the connection stays open for the events.
    case subscribe(Set<SubscriptionEvent>)

    /// The workspaces that exist from the start and have default keys: 1 to 9.
    public static let defaultWorkspaces: [WorkspaceName] = (1...9).map { WorkspaceName(integerLiteral: $0) }

    public var name: String {
        switch self {
        case .focus, .focusWithin: "focus"
        case .move: "move"
        case .workspace: "workspace"
        case .workspaceBackAndForth: "workspace-back-and-forth"
        case .moveNodeToWorkspace: "move-node-to-workspace"
        case .moveWorkspaceToMonitor: "move-workspace-to-monitor"
        case .summonWorkspace: "summon-workspace"
        case .focusMonitor: "focus-monitor"
        case .layout: "layout"
        case .resize: "resize"
        case .balance: "balance"
        case .runCallback: "run-callback"
        case .toggleFloating: "toggle-floating"
        case .joinWith: "join-with"
        case .flattenWorkspaceTree: "flatten-workspace-tree"
        case .closeAllWindowsButCurrent: "close-all-windows-but-current"
        case .mode: "mode"
        case .execAndForget: "exec-and-forget"
        case .moveMouse: "move-mouse"
        case .workspaceStep: "workspace"
        case .moveNodeToWorkspaceStep: "move-node-to-workspace"
        case .moveNodeToMonitor: "move-node-to-monitor"
        case .swap: "swap"
        case .close: "close"
        case .focusBackAndForth: "focus-back-and-forth"
        case .fullscreen: "fullscreen"
        case .nativeFullscreen: "macos-native-fullscreen"
        case .reloadConfig: "reload-config"
        case .enable: "enable"
        case .disable: "disable"
        case .restoreWindows: "restore-windows"
        case .debugState: "debug-state"
        case .listWindows, .queryWindows: "list-windows"
        case .listWorkspaces: "list-workspaces"
        case .listMonitors: "list-monitors"
        case .ping: "ping"
        case .subscribe: "subscribe"
        }
    }

    public var arguments: [String] {
        switch self {
        case .focus(let direction), .move(let direction), .joinWith(let direction): [direction.rawValue]
        case .focusWithin(let direction, _, _): [direction.rawValue]
        case .mode(let name): [name]
        case .execAndForget(let text): [text]
        case .moveMouse(let target): [target.rawValue]
        case .workspaceStep(let next, let wrap): (wrap ? ["--wrap-around"] : []) + [next ? "next" : "prev"]
        case .moveNodeToWorkspaceStep(let next, let name, let follow, let wrap):
            (follow ? ["--focus-follows-window"] : []) + (wrap ? ["--wrap-around"] : [])
                + [next.map { $0 ? "next" : "prev" } ?? name?.raw ?? ""]
        case .moveNodeToMonitor(let target, let wrap, let follow):
            (follow ? ["--focus-follows-window"] : []) + (wrap ? ["--wrap-around"] : []) + [
                target.description
            ]
        case .swap(let direction): [direction.rawValue]
        case .close(let quit): quit ? ["--quit-if-last-window"] : []
        case .fullscreen(let state, let noOuterGaps):
            (state.map { [$0 ? "on" : "off"] } ?? []) + (noOuterGaps ? ["--no-outer-gaps"] : [])
        case .nativeFullscreen(let state): state.map { [$0 ? "on" : "off"] } ?? []
        case .workspace(let name), .moveNodeToWorkspace(let name), .summonWorkspace(let name): [name.raw]
        case .moveWorkspaceToMonitor(let target, let wrap), .focusMonitor(let target, let wrap):
            (wrap ? ["--wrap-around"] : []) + [target.description]
        case .layout(let changes): changes.map(\.word)
        case .runCallback(let every): (every ? ["--for-every-window"] : []) + ["on-window-detected"]
        case .resize(let dimension, let amount):
            [dimension.rawValue, amount > 0 ? "+\(amount)" : String(amount)]
        case .subscribe(let events):
            events.count == SubscriptionEvent.allCases.count ? ["all"] : events.map(\.rawValue).sorted()
        default: []
        }
    }

    public var words: [String] { [name] + options + arguments }

    /// Options with a value, such as `--boundaries workspace`, written before the arguments.
    public var options: [String] {
        switch self {
        case .focusWithin(_, let boundaries, let action):
            ["--boundaries", boundaries.rawValue, "--boundaries-action", action.rawValue]
        default: queryWords ?? []
        }
    }

    public var description: String { words.joined(separator: " ") }

    public var spec: CommandSpec {
        // Every case has a spec; the tests check it, so this never falls back.
        CommandSpec.named(name) ?? CommandSpec(name: name, arguments: [], summary: .init(en: "", uk: ""))
    }

    // MARK: - Parsing

    /// Parse a line such as `focus left`. Words are separated by spaces or tabs.
    public static func parse(_ line: String) throws(CommandError) -> Command {
        // A shell command keeps its own spacing and quotes.
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        let name = "exec-and-forget"
        if trimmed.hasPrefix(name), let next = trimmed.dropFirst(name.count).first,
            next == " " || next == "\t"
        {
            let text = trimmed.dropFirst(name.count).drop { $0 == " " || $0 == "\t" }
            return .execAndForget(String(text))
        }
        return try parse(words: line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init))
    }

    public static func parse(words: [String]) throws(CommandError) -> Command {
        guard let name = words.first else { throw .empty }
        guard let spec = CommandSpec.named(name) else {
            throw .unknownCommand(name, suggestion: CommandSpec.closestName(to: name))
        }
        var arguments = Array(words.dropFirst())
        var options: [String: String] = [:]
        for option in spec.options {
            guard let index = arguments.firstIndex(of: option.name) else { continue }
            let value = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            guard !value.isEmpty, option.accepts(value) else {
                throw .invalidArgument(spec, argument: option, value: value)
            }
            options[option.name] = value
            arguments.removeSubrange(index...min(index + 1, arguments.count - 1))
        }
        let flags = Set(arguments.filter { spec.flags.contains($0) })
        arguments.removeAll { spec.flags.contains($0) }
        let countFits =
            spec.arguments.last?.isVariadic == true
            ? arguments.count >= spec.arguments.count : arguments.count == spec.arguments.count
        guard countFits else {
            throw .wrongArgumentCount(spec, given: arguments.count)
        }
        func value<T>(_ index: Int, _ convert: (String) -> T?) throws(CommandError) -> T {
            let argument = arguments[index]
            guard let result = convert(argument) else {
                throw .invalidArgument(spec, argument: spec.arguments[index], value: argument)
            }
            return result
        }
        let direction = { (word: String) in Direction(rawValue: word) }
        let workspace = { (word: String) in WorkspaceName(validating: word) }
        switch name {
        case "focus":
            let direction = try value(0, direction)
            guard !options.isEmpty else { return .focus(direction) }
            return .focusWithin(
                direction,
                boundaries: options["--boundaries"].flatMap(FocusBoundaries.init) ?? .allMonitorsOuterFrame,
                action: options["--boundaries-action"].flatMap(FocusBoundariesAction.init) ?? .stop)
        case "move": return .move(try value(0, direction))
        case "workspace":
            if let word = arguments.first, word == "next" || word == "prev" {
                return .workspaceStep(next: word == "next", wrapAround: flags.contains("--wrap-around"))
            }
            return .workspace(try value(0, workspace))
        case "workspace-back-and-forth": return .workspaceBackAndForth
        case "move-node-to-workspace":
            let follow = flags.contains("--focus-follows-window")
            let wrap = flags.contains("--wrap-around")
            if let word = arguments.first, word == "next" || word == "prev" {
                return .moveNodeToWorkspaceStep(
                    next: word == "next", name: nil, follow: follow, wrapAround: wrap)
            }
            let name = try value(0, workspace)
            guard follow else { return .moveNodeToWorkspace(name) }
            return .moveNodeToWorkspaceStep(next: nil, name: name, follow: true, wrapAround: false)
        case "move-node-to-monitor":
            return .moveNodeToMonitor(
                try value(0, DisplayTarget.init), wrapAround: flags.contains("--wrap-around"),
                follow: flags.contains("--focus-follows-window"))
        case "swap": return .swap(try value(0, direction))
        case "close": return .close(quitIfLastWindow: flags.contains("--quit-if-last-window"))
        case "focus-back-and-forth": return .focusBackAndForth
        case "fullscreen", "macos-native-fullscreen":
            if flags.contains("on") && flags.contains("off") {
                throw .invalidArgument(spec, argument: ArgumentSpec.onOff, value: "on off")
            }
            let state: Bool? = flags.contains("on") ? true : flags.contains("off") ? false : nil
            return name == "fullscreen"
                ? .fullscreen(state, noOuterGaps: flags.contains("--no-outer-gaps"))
                : .nativeFullscreen(state)
        case "move-workspace-to-monitor":
            return .moveWorkspaceToMonitor(
                try value(0, DisplayTarget.init), wrapAround: flags.contains("--wrap-around"))
        case "summon-workspace": return .summonWorkspace(try value(0, workspace))
        case "focus-monitor":
            return .focusMonitor(
                try value(0, DisplayTarget.init), wrapAround: flags.contains("--wrap-around"))
        case "layout":
            var changes: [LayoutChange] = []
            for index in arguments.indices {
                let argument = arguments[index]
                guard let change = LayoutChange(word: argument) else {
                    throw .invalidArgument(spec, argument: spec.arguments[0], value: argument)
                }
                changes.append(change)
            }
            return .layout(changes)
        case "resize":
            return .resize(
                try value(0) { ResizeDimension(rawValue: $0) }, try value(1) { ArgumentSpec.amount($0) })
        case "balance": return .balance
        case "run-callback":
            _ = try value(0) { ArgumentSpec.callback.accepts($0) ? $0 : nil }
            return .runCallback(forEveryWindow: flags.contains("--for-every-window"))
        case "toggle-floating": return .toggleFloating
        case "join-with": return .joinWith(try value(0, direction))
        case "flatten-workspace-tree": return .flattenWorkspaceTree
        case "close-all-windows-but-current": return .closeAllWindowsButCurrent
        case "exec-and-forget": return .execAndForget(arguments.joined(separator: " "))
        case "move-mouse": return .moveMouse(try value(0) { MouseTarget(rawValue: $0) })
        case "mode": return .mode(try value(0) { ArgumentSpec.mode.accepts($0) ? $0 : nil })
        case "reload-config": return .reloadConfig
        case "enable": return .enable
        case "disable": return .disable
        case "restore-windows": return .restoreWindows
        case "debug-state": return .debugState
        case "subscribe":
            guard let events = SubscriptionEvent.parse(arguments) else {
                let wrong = arguments.first { SubscriptionEvent.parse([$0]) == nil } ?? ""
                throw .invalidArgument(spec, argument: .event, value: wrong)
            }
            return .subscribe(events)
        case "list-windows", "list-workspaces", "list-monitors":
            return try parseQuery(name, flags: flags, options: options, spec: spec) ?? .ping
        default: return .ping
        }
    }
}

public enum CommandError: Error, Hashable, Sendable, CustomStringConvertible {
    case empty
    case unknownCommand(String, suggestion: String?)
    case wrongArgumentCount(CommandSpec, given: Int)
    case invalidArgument(CommandSpec, argument: ArgumentSpec, value: String)
    /// Two filters that exclude each other, such as `--all` and `--focused`.
    case conflictingOptions(CommandSpec)

    public var description: String {
        switch self {
        case .empty:
            return "no command given; run `vhspaces --help` for the list"
        case .unknownCommand(let name, let suggestion?):
            return "unknown command '\(name)'; did you mean '\(suggestion)'?"
        case .unknownCommand(let name, nil):
            return "unknown command '\(name)'; run `vhspaces --help` for the list"
        case .wrongArgumentCount(let spec, let given):
            let expected =
                switch (spec.arguments.count, spec.arguments.last?.isVariadic == true) {
                case (_, true):
                    "at least \(spec.arguments.count) argument\(spec.arguments.count == 1 ? "" : "s")"
                case (0, _): "no arguments"
                case (1, _): "1 argument"
                default: "\(spec.arguments.count) arguments"
                }
            return "\(spec.name) takes \(expected), got \(given); usage: \(spec.usage)"
        case .invalidArgument(let spec, let argument, let value):
            return "\(spec.name): '\(value)' is not a valid \(argument.name); use \(argument.choices)"
        case .conflictingOptions(let spec):
            return "\(spec.name): give only one filter; usage: \(spec.usage)"
        }
    }
}
