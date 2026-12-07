// The query commands for status bars and scripts: `list-windows`, `list-workspaces` and
// `list-monitors` with filters, `--format` and `--json`.

/// How a query prints its result: one line per item from `format`, or JSON objects with every
/// field.
public struct QueryOutput: Hashable, Sendable {
    /// Text with `%{field}` placeholders; nil for the command's default.
    public var format: String?
    public var json: Bool

    public init(format: String? = nil, json: Bool = false) {
        self.format = format
        self.json = json
    }

    /// `["--format", …, "--json"]`
    var words: [String] { (format.map { ["--format", $0] } ?? []) + (json ? ["--json"] : []) }

    /// The `%{field}` names in `format` that are not in `fields`.
    func unknownFields(_ fields: [String]) -> [String] {
        guard let format else { return [] }
        return Self.placeholders(in: format).filter { !fields.contains($0) }
    }

    static func placeholders(in format: String) -> [String] {
        format.matches(of: /%\{([^}]*)\}/).map { String($0.output.1) }
    }

    /// `format` with each placeholder replaced by its value.
    static func render(_ format: String, _ values: [String: String]) -> String {
        format.replacing(/%\{([^}]*)\}/) { match in values[String(match.output.1)] ?? "" }
    }
}

/// `list-windows --all | --focused | --workspace <name|focused|visible>`
public enum WindowScope: Hashable, Sendable {
    case all
    case focused
    case workspace(String)
}

/// `list-workspaces --monitor <focused|all|N>`
public enum MonitorScope: Hashable, Sendable {
    case all
    case focused
    case number(Int)

    init?(_ word: String) {
        switch word {
        case "all": self = .all
        case "focused": self = .focused
        default:
            guard let number = Int(word), number >= 1 else { return nil }
            self = .number(number)
        }
    }

    var word: String {
        switch self {
        case .all: "all"
        case .focused: "focused"
        case .number(let number): String(number)
        }
    }
}

public struct WorkspaceQuery: Hashable, Sendable {
    /// `--focused`: only the current workspace.
    public var focused: Bool
    /// `--monitor`; `--all` and no filter are `.all`.
    public var monitor: MonitorScope
    /// `--empty yes|no`
    public var empty: Bool?
    /// `--visible yes|no`
    public var visible: Bool?
    public var output: QueryOutput

    public init(
        focused: Bool = false, monitor: MonitorScope = .all, empty: Bool? = nil, visible: Bool? = nil,
        output: QueryOutput = QueryOutput()
    ) {
        self.focused = focused
        self.monitor = monitor
        self.empty = empty
        self.visible = visible
        self.output = output
    }
}

public enum QueryField {
    public static let windows = [
        "window-id", "window-title", "app-name", "app-bundle-id", "app-pid", "workspace", "monitor-id",
        "monitor-name",
    ]
    public static let workspaces = [
        "workspace", "workspace-is-focused", "workspace-is-visible", "monitor-id", "monitor-name",
    ]
    public static let monitors = ["monitor-id", "monitor-name", "monitor-is-main", "workspace"]

    public static let windowFormat = "%{window-id} | %{app-name} | %{window-title}"
    public static let workspaceFormat = "%{workspace}"
    public static let monitorFormat = "%{monitor-id} | %{monitor-name}"
}

extension ArgumentSpec {
    static let format = ArgumentSpec(name: "--format", values: [], isText: true)
    static let windowWorkspace = ArgumentSpec(name: "--workspace", values: [], isWorkspaceName: true)
    static let monitor = ArgumentSpec(name: "--monitor", values: ["focused", "all"], range: 1...9)
    static let empty = ArgumentSpec(name: "--empty", values: ["yes", "no"])
    static let visible = ArgumentSpec(name: "--visible", values: ["yes", "no"])
}

extension Command {
    static func parseQuery(
        _ name: String, flags: Set<String>, options: [String: String], spec: CommandSpec
    ) throws(CommandError) -> Command? {
        let output = QueryOutput(format: options["--format"], json: flags.contains("--json"))
        let fields: [String]
        let command: Command
        switch name {
        case "list-windows":
            let given = [flags.contains("--all"), flags.contains("--focused"), options["--workspace"] != nil]
            guard given.contains(true) || output != QueryOutput() else { return .listWindows }
            guard given.filter({ $0 }).count <= 1 else { throw .conflictingOptions(spec) }
            let scope: WindowScope =
                flags.contains("--focused") ? .focused : options["--workspace"].map { .workspace($0) } ?? .all
            fields = QueryField.windows
            command = .queryWindows(scope, output)
        case "list-workspaces":
            let given = [flags.contains("--all"), flags.contains("--focused"), options["--monitor"] != nil]
            guard given.filter({ $0 }).count <= 1 else { throw .conflictingOptions(spec) }
            fields = QueryField.workspaces
            command = .listWorkspaces(
                WorkspaceQuery(
                    focused: flags.contains("--focused"),
                    monitor: options["--monitor"].flatMap(MonitorScope.init) ?? .all,
                    empty: options["--empty"].map { $0 == "yes" },
                    visible: options["--visible"].map { $0 == "yes" }, output: output))
        case "list-monitors":
            fields = QueryField.monitors
            command = .listMonitors(focused: flags.contains("--focused"), output)
        default:
            return nil
        }
        if let unknown = output.unknownFields(fields).first {
            throw .invalidArgument(
                spec, argument: ArgumentSpec(name: "--format field", values: fields), value: "%{\(unknown)}")
        }
        return command
    }

    /// The words of a query command after its name.
    var queryWords: [String]? {
        switch self {
        case .queryWindows(let scope, let output):
            let filter: [String] =
                switch scope {
                case .all: ["--all"]
                case .focused: ["--focused"]
                case .workspace(let name): ["--workspace", name]
                }
            return filter + output.words
        case .listWorkspaces(let query):
            var words: [String] =
                query.focused
                ? ["--focused"] : query.monitor == .all ? ["--all"] : ["--monitor", query.monitor.word]
            if let empty = query.empty { words += ["--empty", empty ? "yes" : "no"] }
            if let visible = query.visible { words += ["--visible", visible ? "yes" : "no"] }
            return words + query.output.words
        case .listMonitors(let focused, let output):
            return (focused ? ["--focused"] : []) + output.words
        default:
            return nil
        }
    }
}
