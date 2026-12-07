// The config file, ~/.config/vhspaces/vhspaces.toml: settings over the built-in defaults.
//
// `ConfigOption.all` describes every setting. It drives the checks below and the generated
// Config reference (docs/src/content/docs/reference/config.md and its uk/ twin).

/// A rule for the windows of one app, from a `[[rule]]` table.
public struct WindowRule: Hashable, Sendable {
    /// Bundle ID, e.g. `com.apple.TextEdit`.
    public var app: String
    /// Do not tile its windows.
    public var float = false
    /// Open its windows on this workspace.
    public var workspace: String?

    public init(app: String, float: Bool = false, workspace: String? = nil) {
        self.app = app
        self.float = float
        self.workspace = workspace
    }
}

public struct Config: Hashable, Sendable {
    public var gaps = Gaps(inner: 8, outer: 8)
    /// Bundle IDs of the only apps to manage; empty means every app.
    public var allow: [String] = []
    public var dryRun = false
    public var bindings: [Keybinding] = Keybinding.defaults
    public var rules: [WindowRule] = []
    /// The workspaces that always exist, in this order.
    public var workspaces: [String] = Command.defaultWorkspaces.map(\.raw)

    public init() {}

    public static let defaults = Config()

    /// The first rule for the window's app, if any.
    public func rule(for window: WindowInfo) -> WindowRule? {
        guard let bundleID = window.app.bundleID else { return nil }
        return rules.first { $0.app == bundleID }
    }

    // MARK: - Parsing

    public static func parse(_ text: String) throws(ConfigError) -> Config {
        let document: TOMLDocument
        do {
            document = try TOML.parse(text)
        } catch {
            throw ConfigError(line: error.line, message: error.message)
        }
        var config = Config()
        var bindings = Dictionary(uniqueKeysWithValues: Keybinding.defaults.map { ($0.keys, $0.command) })
        var order = Keybinding.defaults.map(\.keys)
        var bindingLines: [KeyCombo: Int] = [:]

        for entry in document.entries {
            let line = entry.line
            if entry.path.hasPrefix("bindings.") {
                let text = String(entry.path.dropFirst("bindings.".count))
                let keys: KeyCombo
                do {
                    keys = try KeyCombo.parse(text)
                } catch {
                    throw ConfigError(line: line, message: error.description)
                }
                guard keys != Keybinding.panic else {
                    throw ConfigError(line: line, message: "\(keys) is the panic key and cannot be changed")
                }
                if let first = bindingLines[keys] {
                    throw ConfigError(line: line, message: "\(keys) is bound twice (first on line \(first))")
                }
                bindingLines[keys] = line
                let words = try string(entry)
                if words.allSatisfy(\.isWhitespace) {
                    bindings[keys] = nil
                    continue
                }
                do {
                    bindings[keys] = try Command.parse(words)
                } catch {
                    throw ConfigError(line: line, message: "\(text): \(error.description)")
                }
                if !order.contains(keys) { order.append(keys) }
                continue
            }
            switch entry.path {
            case "gaps.inner": config.gaps.inner = Double(try integer(entry, in: 0...200))
            case "gaps.outer": config.gaps.outer = Double(try integer(entry, in: 0...200))
            case "allow": config.allow = try strings(entry)
            case "dry-run": config.dryRun = try boolean(entry)
            case "workspaces": config.workspaces = try workspaceNames(entry)
            case "bindings", "gaps", "rule":
                throw ConfigError(line: line, message: "`\(entry.path)` is a table: write [\(entry.path)]")
            default:
                throw ConfigError(line: line, message: unknown(entry.path, among: ConfigOption.keys))
            }
        }
        for table in document.tables where !table.name.isEmpty && !["gaps", "bindings"].contains(table.name) {
            throw ConfigError(
                line: table.line, message: unknown("[\(table.name)]", among: ["[gaps]", "[bindings]"]))
        }
        for (name, elements) in document.arrays where name != "rule" {
            throw ConfigError(
                line: elements.first?.line ?? 0, message: unknown("[[\(name)]]", among: ["[[rule]]"]))
        }
        config.rules = try (document.arrays["rule"] ?? []).map(rule)
        config.bindings = order.compactMap { keys in bindings[keys].map { Keybinding(keys, $0) } }
        return config
    }

    private static func rule(_ table: TOMLTable) throws(ConfigError) -> WindowRule {
        var rule = WindowRule(app: "")
        for entry in table.entries {
            switch entry.path {
            case "app": rule.app = try string(entry)
            case "float": rule.float = try boolean(entry)
            case "workspace": rule.workspace = try workspaceName(entry)
            default:
                throw ConfigError(
                    line: entry.line,
                    message: unknown(entry.path, among: ["app", "float", "workspace"], in: "[[rule]]"))
            }
        }
        guard !rule.app.isEmpty else {
            throw ConfigError(
                line: table.line,
                message: "[[rule]] needs `app`, the app's bundle ID, such as app = \"com.apple.Safari\"")
        }
        return rule
    }

    // MARK: - Values

    private static func string(_ entry: TOMLEntry) throws(ConfigError) -> String {
        guard case .string(let text) = entry.value else { throw wrongType(entry, "text in quotes") }
        return text
    }

    private static func strings(_ entry: TOMLEntry) throws(ConfigError) -> [String] {
        guard case .array(let values) = entry.value else { throw wrongType(entry, "a list of text") }
        var result: [String] = []
        for value in values {
            guard case .string(let text) = value else { throw wrongType(entry, "a list of text") }
            result.append(text)
        }
        return result
    }

    /// A workspace name in quotes, or a whole number such as 9.
    private static func workspaceName(_ entry: TOMLEntry) throws(ConfigError) -> String {
        let text: String
        switch entry.value {
        case .string(let value): text = value
        case .integer(let number): text = String(number)
        default: throw wrongType(entry, "a workspace name such as \"S\" or a number")
        }
        guard WorkspaceName.isValid(text) else { throw invalidName(entry, text) }
        return text
    }

    private static func workspaceNames(_ entry: TOMLEntry) throws(ConfigError) -> [String] {
        guard case .array(let values) = entry.value, !values.isEmpty else {
            throw wrongType(entry, "a list of workspace names such as [\"1\", \"2\", \"S\"]")
        }
        var names: [String] = []
        for value in values {
            let text: String
            switch value {
            case .string(let value): text = value
            case .integer(let number): text = String(number)
            default: throw wrongType(entry, "a list of workspace names such as [\"1\", \"2\", \"S\"]")
            }
            guard WorkspaceName.isValid(text) else { throw invalidName(entry, text) }
            if let same = names.first(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) {
                throw ConfigError(
                    line: entry.line, message: "`\(entry.path)` lists \"\(same)\" twice (names ignore case)")
            }
            names.append(text)
        }
        return names
    }

    private static func invalidName(_ entry: TOMLEntry, _ text: String) -> ConfigError {
        ConfigError(
            line: entry.line,
            message:
                "`\(entry.path)`: \"\(text)\" is not a workspace name; use up to \(WorkspaceName.maxLength) letters, digits, - or _"
        )
    }

    private static func boolean(_ entry: TOMLEntry) throws(ConfigError) -> Bool {
        guard case .boolean(let flag) = entry.value else { throw wrongType(entry, "true or false") }
        return flag
    }

    private static func integer(_ entry: TOMLEntry, in range: ClosedRange<Int>) throws(ConfigError) -> Int {
        guard case .integer(let number) = entry.value else {
            throw wrongType(entry, "a number from \(range.lowerBound) to \(range.upperBound)")
        }
        guard range.contains(number) else {
            throw ConfigError(
                line: entry.line,
                message:
                    "`\(entry.path)` must be from \(range.lowerBound) to \(range.upperBound), not \(number)")
        }
        return number
    }

    private static func wrongType(_ entry: TOMLEntry, _ expected: String) -> ConfigError {
        ConfigError(line: entry.line, message: "`\(entry.path)` must be \(expected), not \(entry.value.kind)")
    }

    private static func unknown(_ key: String, among known: [String], in table: String? = nil) -> String {
        let place = table.map { " in \($0)" } ?? ""
        let prefix = known.first { key.count >= 3 && ($0.hasPrefix(key) || key.hasPrefix($0)) }
        let closest = known.min { CommandSpec.editDistance(key, $0) < CommandSpec.editDistance(key, $1) }
        let suggestion =
            prefix
            ?? closest.flatMap { CommandSpec.editDistance(key, $0) <= max(2, key.count / 3) ? $0 : nil }
        if let suggestion {
            return "unknown setting `\(key)`\(place); did you mean `\(suggestion)`?"
        }
        return "unknown setting `\(key)`\(place); known: \(known.map { "`\($0)`" }.joined(separator: ", "))"
    }
}

public struct ConfigError: Error, Hashable, Sendable, CustomStringConvertible {
    public var line: Int
    public var message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }

    public var description: String { "line \(line): \(message)" }
}

/// A setting, for the checks and the generated reference.
public struct ConfigOption: Hashable, Sendable {
    /// `gaps.inner`, or a table such as `[bindings]`.
    public var key: String
    public var type: Localized
    public var defaultValue: String
    public var summary: Localized

    public static let all: [ConfigOption] = [
        ConfigOption(
            key: "gaps.inner", type: Localized(en: "number, 0 to 200", uk: "число від 0 до 200"),
            defaultValue: "8",
            summary: Localized(
                en: "Points between neighbouring windows.", uk: "Відстань між сусідніми вікнами в пунктах.")),
        ConfigOption(
            key: "gaps.outer", type: Localized(en: "number, 0 to 200", uk: "число від 0 до 200"),
            defaultValue: "8",
            summary: Localized(
                en: "Points between the windows and the edges of the screen.",
                uk: "Відстань між вікнами й краями екрана в пунктах.")),
        ConfigOption(
            key: "allow", type: Localized(en: "list of bundle IDs", uk: "список ідентифікаторів програм"),
            defaultValue: "`[]`",
            summary: Localized(
                en: "Manage only these apps' windows, such as `[\"com.apple.TextEdit\"]`. Empty: every app.",
                uk:
                    "Керувати вікнами лише цих програм, наприклад `[\"com.apple.TextEdit\"]`. Порожній: усіма."
            )),
        ConfigOption(
            key: "dry-run", type: Localized(en: "true or false", uk: "true або false"),
            defaultValue: "`false`",
            summary: Localized(
                en: "Work out the layout but never move a window. For trying VHSpaces out.",
                uk: "Обчислювати розкладку, але не рухати вікна. Щоб спробувати VHSpaces.")),
        ConfigOption(
            key: "workspaces", type: Localized(en: "list of names", uk: "список назв"),
            defaultValue: "`[\"1\", …, \"9\"]`",
            summary: Localized(
                en:
                    "The workspaces that always exist, in this order, even when empty, such as `[\"1\", \"2\", \"S\"]`. Any other name is created when used and goes away when it is empty and not on a display. A name is up to 16 letters, digits, `-` or `_`; case does not matter.",
                uk:
                    "Робочі простори, які існують завжди, у цьому порядку, навіть порожні, наприклад `[\"1\", \"2\", \"S\"]`. Будь-яка інша назва створюється, коли її вжито, і зникає, коли простір порожній і його немає на дисплеї. Назва — до 16 літер, цифр, `-` або `_`; регістр не важить."
            )),
        ConfigOption(
            key: "[bindings]", type: Localized(en: "table", uk: "таблиця"),
            defaultValue: "",
            summary: Localized(
                en:
                    "Keys and the commands they run, such as `alt-enter = \"layout toggle\"`. They change or add to the default keybindings; `\"\"` turns a key off.",
                uk:
                    "Клавіші й команди, які вони виконують, наприклад `alt-enter = \"layout toggle\"`. Вони змінюють або доповнюють типові гарячі клавіші; `\"\"` вимикає клавішу."
            )),
        ConfigOption(
            key: "[[rule]]", type: Localized(en: "list of tables", uk: "список таблиць"), defaultValue: "",
            summary: Localized(
                en:
                    "A rule for one app's new windows: `app` (bundle ID, required), `float = true` to not tile them, `workspace = \"S\"` (or a number) to open them on that workspace.",
                uk:
                    "Правило для нових вікон однієї програми: `app` (ідентифікатор програми, обов'язково), `float = true`, щоб не розкладати їх, `workspace = \"S\"` (або число), щоб відкривати їх у цьому просторі."
            )),
    ]

    static var keys: [String] { all.map(\.key).filter { !$0.hasPrefix("[") } }

    /// A complete config file, shown in the docs; a test checks that it parses.
    public static let example = """
        # ~/.config/vhspaces/vhspaces.toml
        workspaces = ["1", "2", "3", "S"]   # always there, in this order

        [gaps]
        inner = 12
        outer = 4

        [bindings]
        alt-enter = "layout toggle"   # an extra key
        alt-slash = ""                # turn a default key off
        alt-s = "workspace S"         # a workspace with a name
        alt-shift-s = "move-node-to-workspace S"

        # System Settings: never tile it
        [[rule]]
        app = "com.apple.systempreferences"
        float = true

        # Music: always on workspace 9
        [[rule]]
        app = "com.apple.Music"
        workspace = 9

        # Slack: always on workspace S
        [[rule]]
        app = "com.tinyspeck.slackmacgap"
        workspace = "S"

        """
}
