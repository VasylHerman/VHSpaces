// The commands VHSpaces understands, shared by the CLI, hotkeys (#13) and the config (#15).
//
// A command is a line of words, e.g. `focus left` or `layout toggle`. `Command.parse` turns it
// into a typed value with helpful errors; `description` turns it back into the same words.

public enum Direction: String, CaseIterable, Hashable, Sendable, Codable {
    case left, right, up, down
}

/// The argument of `layout`.
public enum LayoutChange: Hashable, Sendable {
    case set(Orientation)
    case toggle
    /// Windows on top of each other, each shifted a little.
    case accordion
    /// Windows side by side or stacked again, keeping the orientation.
    case tiles
}

public enum Command: Hashable, Sendable, CustomStringConvertible {
    case focus(Direction)
    case move(Direction)
    case workspace(Int)
    case moveNodeToWorkspace(Int)
    case layout(LayoutChange)
    case resize(ResizeDimension, Int)
    case balance
    case toggleFloating
    case reloadConfig
    case enable
    case disable
    case restoreWindows
    case debugState
    case listWindows
    case ping

    /// Workspaces are numbered 1 to 9.
    public static let workspaces = 1...9

    public var name: String {
        switch self {
        case .focus: "focus"
        case .move: "move"
        case .workspace: "workspace"
        case .moveNodeToWorkspace: "move-node-to-workspace"
        case .layout: "layout"
        case .resize: "resize"
        case .balance: "balance"
        case .toggleFloating: "toggle-floating"
        case .reloadConfig: "reload-config"
        case .enable: "enable"
        case .disable: "disable"
        case .restoreWindows: "restore-windows"
        case .debugState: "debug-state"
        case .listWindows: "list-windows"
        case .ping: "ping"
        }
    }

    public var arguments: [String] {
        switch self {
        case .focus(let direction), .move(let direction): [direction.rawValue]
        case .workspace(let number), .moveNodeToWorkspace(let number): [String(number)]
        case .layout(.set(let orientation)): [orientation.rawValue]
        case .layout(.toggle): ["toggle"]
        case .layout(.accordion): ["accordion"]
        case .layout(.tiles): ["tiles"]
        case .resize(let dimension, let amount):
            [dimension.rawValue, amount > 0 ? "+\(amount)" : String(amount)]
        default: []
        }
    }

    public var words: [String] { [name] + arguments }

    public var description: String { words.joined(separator: " ") }

    public var spec: CommandSpec {
        // Every case has a spec; the tests check it, so this never falls back.
        CommandSpec.named(name) ?? CommandSpec(name: name, arguments: [], summary: .init(en: "", uk: ""))
    }

    // MARK: - Parsing

    /// Parse a line such as `focus left`. Words are separated by spaces or tabs.
    public static func parse(_ line: String) throws(CommandError) -> Command {
        try parse(words: line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init))
    }

    public static func parse(words: [String]) throws(CommandError) -> Command {
        guard let name = words.first else { throw .empty }
        guard let spec = CommandSpec.named(name) else {
            throw .unknownCommand(name, suggestion: CommandSpec.closestName(to: name))
        }
        let arguments = Array(words.dropFirst())
        guard arguments.count == spec.arguments.count else {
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
        let workspace = { (word: String) in Int(word).flatMap { workspaces.contains($0) ? $0 : nil } }
        switch name {
        case "focus": return .focus(try value(0, direction))
        case "move": return .move(try value(0, direction))
        case "workspace": return .workspace(try value(0, workspace))
        case "move-node-to-workspace": return .moveNodeToWorkspace(try value(0, workspace))
        case "layout":
            return .layout(
                try value(0) { word in
                    switch word {
                    case "toggle": .toggle
                    case "accordion": .accordion
                    case "tiles": .tiles
                    default: Orientation(rawValue: word).map(LayoutChange.set)
                    }
                })
        case "resize":
            return .resize(
                try value(0) { ResizeDimension(rawValue: $0) }, try value(1) { ArgumentSpec.amount($0) })
        case "balance": return .balance
        case "toggle-floating": return .toggleFloating
        case "reload-config": return .reloadConfig
        case "enable": return .enable
        case "disable": return .disable
        case "restore-windows": return .restoreWindows
        case "debug-state": return .debugState
        case "list-windows": return .listWindows
        default: return .ping
        }
    }
}

public enum CommandError: Error, Hashable, Sendable, CustomStringConvertible {
    case empty
    case unknownCommand(String, suggestion: String?)
    case wrongArgumentCount(CommandSpec, given: Int)
    case invalidArgument(CommandSpec, argument: ArgumentSpec, value: String)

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
                switch spec.arguments.count {
                case 0: "no arguments"
                case 1: "1 argument"
                default: "\(spec.arguments.count) arguments"
                }
            return "\(spec.name) takes \(expected), got \(given); usage: \(spec.usage)"
        case .invalidArgument(let spec, let argument, let value):
            return "\(spec.name): '\(value)' is not a valid \(argument.name); use \(argument.choices)"
        }
    }
}
