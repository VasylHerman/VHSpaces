// The config file, ~/.config/vhspaces/vhspaces.toml, in the common format of macOS tiling window
// managers, so an existing config works as it is (a symlink is enough): `[mode.main.binding]`,
// `[[on-window-detected]]`, `persistent-workspaces`, `[gaps]` and so on. Settings VHSpaces does
// not support yet are read and listed in `ignored`, never an error.
//
// `ConfigOption.all` describes every supported setting. It drives the generated Config reference
// (docs/src/content/docs/reference/config.md and its uk/ twin).

/// A rule for the windows of one app, from an `[[on-window-detected]]` table.
public struct WindowRule: Hashable, Sendable {
    /// `if.app-id`: bundle ID, e.g. `com.apple.TextEdit`.
    public var app: String?
    /// `if.app-name-regex-substring`: a regular expression found in the app's name, case ignored.
    public var appName: String?
    /// `if.window-title-regex-substring`: a regular expression found in the window's title.
    public var title: String?
    /// `if.workspace`: the workspace the window opens on.
    public var onWorkspace: String?
    /// `check-further-callbacks`: the rules after this one that match apply too.
    public var checkFurther = false
    /// Do not tile its windows (`layout floating`).
    public var float = false
    /// Open its windows on this workspace (`move-node-to-workspace S`).
    public var workspace: String?

    public init(
        app: String? = nil, appName: String? = nil, title: String? = nil, onWorkspace: String? = nil,
        checkFurther: Bool = false, float: Bool = false, workspace: String? = nil
    ) {
        self.app = app
        self.appName = appName
        self.title = title
        self.onWorkspace = onWorkspace
        self.checkFurther = checkFurther
        self.float = float
        self.workspace = workspace
    }

    var hasCondition: Bool { app != nil || appName != nil || title != nil || onWorkspace != nil }

    /// Whether every condition holds for `window` opening on workspace `space`.
    public func matches(_ window: WindowInfo, on space: String) -> Bool {
        if let app, window.app.bundleID != app { return false }
        if let appName, !Self.contains(window.app.name, pattern: appName) { return false }
        if let title, !Self.contains(window.title, pattern: title) { return false }
        if let onWorkspace, onWorkspace.caseInsensitiveCompare(space) != .orderedSame { return false }
        return true
    }

    /// Whether `text` has a match of the regular expression, case ignored.
    static func contains(_ text: String, pattern: String) -> Bool {
        guard let regex = try? Regex(pattern).ignoresCase() else { return false }
        return text.contains(regex)
    }
}

public struct Config: Hashable, Sendable {
    public var gaps = Gaps(inner: 8, outer: 8)
    /// `default-root-container-layout = 'accordion'`: new workspaces stack their windows.
    public var newWorkspaceAccordion = false
    /// `default-root-container-orientation`; nil (`auto`) for side by side on a wide display and
    /// stacked on a tall one.
    public var newWorkspaceOrientation: Orientation?
    /// How far each window of an accordion is shifted, in points.
    public var accordionPadding = Workspace.accordionStep
    public var bindings: [Keybinding] = Keybinding.defaults
    /// The keys of each binding mode but `main` (`[mode.<name>.binding]`), which `mode <name>`
    /// switches to.
    public var modes: [String: [Keybinding]] = [:]
    public var rules: [WindowRule] = []
    /// The workspaces that always exist, in this order.
    public var workspaces: [String] = Command.defaultWorkspaces.map(\.raw)
    /// `on-focused-monitor-changed = ['move-mouse monitor-lazy-center']`: the mouse pointer goes
    /// to the display that gets focus by a key or command.
    public var mouseFollowsFocus = false
    /// `after-startup-command`: commands run once when VHSpaces starts managing windows.
    public var startupCommands: [Command] = []
    /// `on-focus-changed`: commands run when another window gets focus.
    public var focusChangeCommands: [Command] = []
    /// `after-login-command`: commands run once, before `after-startup-command`, when VHSpaces
    /// starts at login.
    public var loginCommands: [Command] = []
    /// `key-mapping`: which physical key each key name in the bindings means.
    public var keyMapping = KeyMapping.qwerty
    /// `automatically-unhide-macos-hidden-apps`: show apps hidden with cmd-h again at once.
    public var unhidesHiddenApps = false
    /// `on-mode-changed`: commands run when the binding mode changes.
    public var modeChangeCommands: [Command] = []
    /// `exec-on-workspace-change`: a program and its arguments, run on every workspace change.
    public var workspaceChangeProgram: [String] = []
    /// `[gaps]` values that differ per display.
    public var gapOverrides: [GapOverride] = []
    /// `[workspace-to-monitor-force-assignment]`: workspaces pinned to a display.
    public var pins: [String: [DisplayPattern]] = [:]
    /// `start-at-login`, when the file sets it.
    public var startAtLogin: Bool?
    /// What the file has that VHSpaces does not support yet, such as
    /// `line 12: after-startup-command`: read, then left alone.
    public var ignored: [String] = []

    public init() {}

    /// Without a config file.
    public static let defaults = Config()

    /// The first rule for the window's app, if any.
    /// What the rules say about `window` opening on workspace `space`: the first rule that
    /// matches, and the ones after it while a matching rule has `check-further-callbacks`. A later
    /// rule's workspace wins; any of them can float the window.
    public func rule(for window: WindowInfo, on space: String) -> WindowRule? {
        var result: WindowRule?
        for rule in rules where rule.matches(window, on: space) {
            var merged = result ?? rule
            merged.float = merged.float || rule.float
            merged.workspace = rule.workspace ?? merged.workspace
            result = merged
            if !rule.checkFurther { break }
        }
        return result
    }

    // MARK: - Parsing

    static let gapKeys = [
        "gaps.inner.horizontal", "gaps.inner.vertical", "gaps.outer.left", "gaps.outer.right",
        "gaps.outer.top", "gaps.outer.bottom",
    ]

    /// A file replaces the defaults, as in the format's other window managers: the keys it binds
    /// are the only keys, and without `persistent-workspaces` (`config-version = 2`) no workspace
    /// is kept when empty. With `config-version = 1` (or none), the workspaces its keys name are.
    public static func parse(_ text: String) throws(ConfigError) -> Config {
        let document: TOMLDocument
        do {
            document = try TOML.parse(text)
        } catch {
            throw ConfigError(line: error.line, message: error.message)
        }
        var config = Config()
        config.bindings = []
        var version = 1
        var persistent: [String]?
        var gaps: [String: Double] = [:]
        // The key mapping first: bindings anywhere in the file use it.
        var mapping = KeyMapping.qwerty
        var customKeys: [String: String] = [:]
        let notation = "key-mapping.key-notation-to-key-code."
        for entry in document.entries where entry.path.hasPrefix("key-mapping.") {
            if entry.path == "key-mapping.preset" {
                let name = try choice(entry, KeyMapping.presets)
                mapping = KeyMapping.preset(name) ?? .qwerty
            } else if entry.path.hasPrefix(notation), case .string(let place) = entry.value,
                KeyCombo.keyCodes[place.lowercased()] != nil
            {
                customKeys[String(entry.path.dropFirst(notation.count))] = place.lowercased()
            } else {
                config.ignored.append("line \(entry.line): \(entry.path): use a US key name such as 'q'")
            }
        }
        mapping = mapping.adding(customKeys)
        config.keyMapping = mapping

        for entry in document.entries where !entry.path.hasPrefix("key-mapping.") {
            let line = entry.line
            let path = entry.path
            if path.hasPrefix("mode.") {
                // mode.<name>.binding.<keys>
                let parts = path.split(separator: ".", maxSplits: 3).map(String.init)
                guard parts.count == 4, parts[2] == "binding" else {
                    config.ignored.append("line \(line): \(path)")
                    continue
                }
                let (mode, keys) = (parts[1], parts[3])
                switch binding(keys, entry, requireModifier: mode == "main", mapping: mapping) {
                case .success(let binding) where mode == "main": config.bindings.append(binding)
                case .success(let binding): config.modes[mode, default: []].append(binding)
                case .failure(let skipped): config.ignored.append("line \(line): \(keys): \(skipped.reason)")
                }
                continue
            }
            let pinPrefix = "workspace-to-monitor-force-assignment."
            if path.hasPrefix(pinPrefix) {
                let name = String(path.dropFirst(pinPrefix.count))
                guard WorkspaceName.isValid(name) else {
                    throw ConfigError(line: line, message: "\"\(name)\" is not a workspace name")
                }
                config.pins[name] = try displayPatterns(entry)
                continue
            }
            switch path {
            case "config-version": version = try integer(entry, in: 1...2)
            case "persistent-workspaces": persistent = try workspaceNames(entry)
            case "start-at-login": config.startAtLogin = try boolean(entry)
            case "default-root-container-layout":
                config.newWorkspaceAccordion = try choice(entry, ["tiles", "accordion"]) == "accordion"
            case "default-root-container-orientation":
                let value = try choice(entry, ["horizontal", "vertical", "auto"])
                config.newWorkspaceOrientation =
                    value == "horizontal" ? .horizontal : value == "vertical" ? .vertical : nil
            case "accordion-padding": config.accordionPadding = Double(try integer(entry, in: 0...200))
            // What VHSpaces does anyway: nothing to ignore.
            case "enable-normalization-flatten-containers" where entry.value == .boolean(true),
                "enable-normalization-opposite-orientation-for-nested-containers"
            where entry.value == .boolean(true),
                "automatically-unhide-macos-hidden-apps" where entry.value == .boolean(false):
                break
            case "automatically-unhide-macos-hidden-apps":
                config.unhidesHiddenApps = try boolean(entry)
            case "after-login-command":
                config.loginCommands = commandList(entry, ignored: &config.ignored)
            case "on-mode-changed":
                config.modeChangeCommands = commandList(entry, ignored: &config.ignored)
            case "after-startup-command":
                config.startupCommands = commandList(entry, ignored: &config.ignored)
            case "on-focus-changed":
                config.focusChangeCommands = commandList(entry, ignored: &config.ignored)
            case "exec-on-workspace-change":
                config.workspaceChangeProgram = try strings(entry)
            case "on-focused-monitor-changed":
                switch entry.value {
                case .array([]): config.mouseFollowsFocus = false
                case .array([.string("move-mouse monitor-lazy-center")]): config.mouseFollowsFocus = true
                default:
                    config.ignored.append(
                        "line \(line): on-focused-monitor-changed: only ['move-mouse monitor-lazy-center'] is supported"
                    )
                }
            case _ where gapKeys.contains(path):
                if case .array(let values) = entry.value,
                    let side = GapSide(rawValue: String(path.dropFirst(5)))
                {
                    // [{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]: per display, then the default.
                    for value in values {
                        switch value {
                        case .integer(let number):
                            gaps[path] = Double(try gapValue(number, entry))
                        case .table(let pairs) where pairs.count == 1:
                            let pair = pairs[0]
                            guard pair.path.hasPrefix("monitor."), case .integer(let number) = pair.value
                            else {
                                throw wrongType(entry, "numbers and { monitor.<display> = number }")
                            }
                            let display = try displayPattern(String(pair.path.dropFirst(8)), entry)
                            config.gapOverrides.append(
                                GapOverride(side, on: display, Double(try gapValue(number, entry))))
                        default:
                            throw wrongType(entry, "numbers and { monitor.<display> = number }")
                        }
                    }
                } else {
                    gaps[path] = Double(try integer(entry, in: 0...200))
                }
            default:
                config.ignored.append("line \(line): \(path)")
            }
        }
        for (name, elements) in document.arrays {
            guard name == "on-window-detected" else {
                config.ignored.append("line \(elements.first?.line ?? 0): [[\(name)]]")
                continue
            }
            for table in elements {
                if let rule = try rule(table, ignored: &config.ignored) { config.rules.append(rule) }
            }
        }
        config.ignored.sort { lineNumber($0) < lineNumber($1) }

        let base = Gaps(inner: 0, outer: 0)
        config.gaps = Gaps(
            horizontal: gaps["gaps.inner.horizontal"] ?? base.innerHorizontal,
            vertical: gaps["gaps.inner.vertical"] ?? base.innerVertical,
            left: gaps["gaps.outer.left"] ?? base.left, right: gaps["gaps.outer.right"] ?? base.right,
            top: gaps["gaps.outer.top"] ?? base.top, bottom: gaps["gaps.outer.bottom"] ?? base.bottom)

        if let persistent {
            config.workspaces = persistent
        } else if version == 1 {
            // The workspaces the keys name, in the order of the keys.
            var names: [String] = []
            for binding in config.bindings {
                switch binding.command {
                case .workspace(let name), .moveNodeToWorkspace(let name):
                    if !names.contains(where: { $0.caseInsensitiveCompare(name.raw) == .orderedSame }) {
                        names.append(name.raw)
                    }
                default: break
                }
            }
            config.workspaces = names
        } else {
            config.workspaces = []
        }
        return config
    }

    private static func lineNumber(_ ignored: String) -> Int {
        Int(ignored.dropFirst("line ".count).prefix { $0.isNumber }) ?? 0
    }

    /// A key and its command, or why VHSpaces leaves it alone.
    private static func binding(
        _ keys: String, _ entry: TOMLEntry, requireModifier: Bool, mapping: KeyMapping
    ) -> Result<
        Keybinding, BindingSkipped
    > {
        let combo: KeyCombo
        do {
            combo = try KeyCombo.parse(keys, requireModifier: requireModifier, mapping: mapping)
        } catch {
            return .failure(BindingSkipped(error.description))
        }
        guard !combo.isSameKeys(as: Keybinding.panic) else {
            return .failure(BindingSkipped("\(combo) is the panic key and cannot be changed"))
        }
        let lines: [String]
        switch entry.value {
        case .string(let text): lines = [text]
        case .array(let values):
            lines = values.compactMap { if case .string(let text) = $0 { text } else { nil } }
        default: return .failure(BindingSkipped("a command must be text in quotes"))
        }
        var commands: [Command] = []
        for line in lines {
            do {
                commands.append(try Command.parse(line))
            } catch {
                return .failure(BindingSkipped("\(line): \(error.description)"))
            }
        }
        guard let binding = Keybinding(combo, commands: commands) else {
            return .failure(BindingSkipped("no command"))
        }
        return .success(binding)
    }

    /// An `[[on-window-detected]]` table: `if.app-id` and `run` with `move-node-to-workspace <name>`
    /// or `layout floating`. Nil, and the reason in `ignored`, for one VHSpaces cannot follow.
    private static func rule(_ table: TOMLTable, ignored: inout [String]) throws(ConfigError) -> WindowRule? {
        let place = "line \(table.line): [[on-window-detected]]"
        var rule = WindowRule()
        var commands: [String] = []
        for entry in table.entries {
            switch entry.path {
            case "if.app-id": rule.app = try string(entry)
            case "if.app-name-regex-substring": rule.appName = try pattern(entry)
            case "if.window-title-regex-substring": rule.title = try pattern(entry)
            case "if.workspace":
                let name = try string(entry)
                guard WorkspaceName.isValid(name) else {
                    throw ConfigError(line: entry.line, message: "\"\(name)\" is not a workspace name")
                }
                rule.onWorkspace = name
            case "run":
                switch entry.value {
                case .string(let text): commands = [text]
                case .array: commands = try strings(entry)
                default: throw wrongType(entry, "a command in quotes or a list of them")
                }
            case "check-further-callbacks": rule.checkFurther = try boolean(entry)
            default:
                ignored.append("\(place): \(entry.path), so the whole rule")
                return nil
            }
        }
        guard rule.hasCondition else {
            ignored.append("\(place): no condition (if.app-id or another), so the whole rule")
            return nil
        }
        for command in commands {
            let words = command.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            switch words.first {
            case "move-node-to-workspace" where words.count >= 2:
                guard let name = words.last, WorkspaceName.isValid(name) else {
                    ignored.append("\(place): \(command)")
                    continue
                }
                rule.workspace = name
            case "layout" where words.dropFirst() == ["floating"]:
                rule.float = true
            case "layout" where words.dropFirst() == ["tiling"]:
                break
            default:
                ignored.append("\(place): \(command)")
            }
        }
        return rule
    }

    // MARK: - Values

    private static func string(_ entry: TOMLEntry) throws(ConfigError) -> String {
        guard case .string(let text) = entry.value else { throw wrongType(entry, "text in quotes") }
        return text
    }

    private static func gapValue(_ number: Int, _ entry: TOMLEntry) throws(ConfigError) -> Int {
        guard (0...200).contains(number) else {
            throw ConfigError(
                line: entry.line, message: "`\(entry.path)` must be from 0 to 200, not \(number)")
        }
        return number
    }

    /// `main`, `secondary`, a number from 1 or a display name pattern, as in `monitor.<display>`.
    private static func displayPattern(_ text: String, _ entry: TOMLEntry) throws(ConfigError)
        -> DisplayPattern
    {
        switch text {
        case "main": return .main
        case "secondary": return .secondary
        default:
            if let number = Int(text) {
                guard number >= 1 else {
                    throw ConfigError(line: entry.line, message: "displays count from 1")
                }
                return .number(number)
            }
            guard (try? Regex(text)) != nil else {
                throw ConfigError(line: entry.line, message: "'\(text)' is not a valid display name pattern")
            }
            return .name(text)
        }
    }

    /// `'main'`, `'secondary'`, a number from 1, a display name pattern, or a list of them.
    private static func displayPatterns(_ entry: TOMLEntry) throws(ConfigError) -> [DisplayPattern] {
        let values: [TOMLValue]
        if case .array(let list) = entry.value { values = list } else { values = [entry.value] }
        var patterns: [DisplayPattern] = []
        for value in values {
            switch value {
            case .string("main"): patterns.append(.main)
            case .string("secondary"): patterns.append(.secondary)
            case .string(let text):
                guard (try? Regex(text)) != nil else {
                    throw ConfigError(
                        line: entry.line, message: "'\(text)' is not a valid display name pattern")
                }
                patterns.append(.name(text))
            case .integer(let number) where number >= 1: patterns.append(.number(number))
            default:
                throw wrongType(
                    entry, "'main', 'secondary', a display number from 1, a name, or a list of them")
            }
        }
        guard !patterns.isEmpty else { throw wrongType(entry, "at least one display") }
        return patterns
    }

    /// A list of command lines; one VHSpaces cannot run is listed in `ignored` and left out.
    private static func commandList(_ entry: TOMLEntry, ignored: inout [String]) -> [Command] {
        let lines: [String]
        switch entry.value {
        case .string(let text): lines = [text]
        case .array(let values):
            lines = values.compactMap { if case .string(let text) = $0 { text } else { nil } }
        default: lines = []
        }
        var commands: [Command] = []
        for line in lines {
            do {
                commands.append(try Command.parse(line))
            } catch {
                ignored.append("line \(entry.line): \(entry.path): \(line): \(error.description)")
            }
        }
        return commands
    }

    /// A regular expression; one that does not compile is an error on its line.
    private static func pattern(_ entry: TOMLEntry) throws(ConfigError) -> String {
        let text = try string(entry)
        guard (try? Regex(text)) != nil else {
            throw ConfigError(line: entry.line, message: "`\(entry.path)` is not a valid regular expression")
        }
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
        guard case .array(let values) = entry.value else {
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

    /// One of `values`, in quotes.
    private static func choice(_ entry: TOMLEntry, _ values: [String]) throws(ConfigError) -> String {
        let quoted = values.map { "'\($0)'" }
        let list = quoted.dropLast().joined(separator: ", ") + " or " + (quoted.last ?? "")
        guard case .string(let text) = entry.value, values.contains(text) else {
            throw ConfigError(line: entry.line, message: "`\(entry.path)` must be \(list)")
        }
        return text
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

}

/// Why a key binding is left alone.
struct BindingSkipped: Error {
    var reason: String
    init(_ reason: String) { self.reason = reason }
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
    /// `config-version`, or a table such as `[gaps]`.
    public var key: String
    public var type: Localized
    public var defaultValue: String
    public var summary: Localized

    public static let all: [ConfigOption] = [
        ConfigOption(
            key: "config-version", type: Localized(en: "1 or 2", uk: "1 або 2"), defaultValue: "`1`",
            summary: Localized(
                en:
                    "With 1, the workspaces your keys name always exist (unless `persistent-workspaces` lists them); with 2, only those in `persistent-workspaces`.",
                uk:
                    "З 1 завжди існують робочі простори, які називають ваші клавіші (якщо їх не перелічує `persistent-workspaces`); з 2 — лише ті, що в `persistent-workspaces`."
            )),
        ConfigOption(
            key: "persistent-workspaces", type: Localized(en: "list of names", uk: "список назв"),
            defaultValue: "",
            summary: Localized(
                en:
                    "The workspaces that always exist, in this order, even when empty, such as `[\"1\", \"2\", \"S\"]`. Any other name is created when used and goes away when it is empty and not on a display. A name is up to 16 letters, digits, `-` or `_`; case does not matter.",
                uk:
                    "Робочі простори, які існують завжди, у цьому порядку, навіть порожні, наприклад `[\"1\", \"2\", \"S\"]`. Будь-яка інша назва створюється, коли її вжито, і зникає, коли простір порожній і його немає на дисплеї. Назва — до 16 літер, цифр, `-` або `_`; регістр не важить."
            )),
        ConfigOption(
            key: "[gaps]", type: Localized(en: "numbers, 0 to 200", uk: "числа від 0 до 200"),
            defaultValue: "`0`",
            summary: Localized(
                en:
                    "Points between windows side by side (`inner.horizontal`) and stacked (`inner.vertical`), and at each edge of the screen (`outer.left`, `outer.right`, `outer.top`, `outer.bottom`). A number, or a list that differs per display: `[{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]`, where the last plain number is for the other displays.",
                uk:
                    "Відстань у пунктах між вікнами поруч (`inner.horizontal`) і одне над одним (`inner.vertical`) та біля кожного краю екрана (`outer.left`, `outer.right`, `outer.top`, `outer.bottom`). Число або список, що відрізняється для дисплеїв: `[{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]`, де останнє звичайне число — для решти дисплеїв."
            )),
        ConfigOption(
            key: "default-root-container-layout",
            type: Localized(en: "'tiles' or 'accordion'", uk: "'tiles' або 'accordion'"),
            defaultValue: "`'tiles'`",
            summary: Localized(
                en:
                    "How a workspace lays out its windows when it gets its first one. `layout` keys still change it.",
                uk:
                    "Як робочий простір розкладає вікна, коли отримує перше. Клавіші `layout` усе одно змінюють це."
            )),
        ConfigOption(
            key: "default-root-container-orientation",
            type: Localized(
                en: "'horizontal', 'vertical' or 'auto'", uk: "'horizontal', 'vertical' або 'auto'"),
            defaultValue: "`'auto'`",
            summary: Localized(
                en:
                    "Side by side, stacked, or `auto`: side by side on a display wider than tall, stacked on a taller one.",
                uk:
                    "Поруч, одне над одним або `auto`: поруч на дисплеї, ширшому за висоту, одне над одним — на вищому."
            )),
        ConfigOption(
            key: "accordion-padding", type: Localized(en: "number, 0 to 200", uk: "число від 0 до 200"),
            defaultValue: "`30`",
            summary: Localized(
                en:
                    "Points each window of an accordion is shifted from the one before, so the edges of the others show. On a small screen it is less, so every window keeps most of the space.",
                uk:
                    "На скільки пунктів кожне вікно акордеона зсунуте від попереднього, щоб було видно краї інших. На малому екрані менше, щоб кожне вікно мало більшу частину місця."
            )),
        ConfigOption(
            key: "[mode.main.binding]", type: Localized(en: "table", uk: "таблиця"), defaultValue: "",
            summary: Localized(
                en:
                    "Keys and the commands they run, such as `alt-h = 'focus left'`, or a list of commands run in order. These are the only keys: without a config file VHSpaces uses its default keys.",
                uk:
                    "Клавіші й команди, які вони виконують, наприклад `alt-h = 'focus left'`, або список команд, що виконуються по черзі. Діють лише ці клавіші: без файла налаштувань VHSpaces використовує свої типові."
            )),
        ConfigOption(
            key: "[mode.<name>.binding]", type: Localized(en: "table", uk: "таблиця"), defaultValue: "",
            summary: Localized(
                en:
                    "The keys of a binding mode, which `mode <name>` switches to instead of the main ones until `mode main`. Keys here may have no modifier, such as `esc` or `r`.",
                uk:
                    "Клавіші режиму, на які `mode <name>` замінює основні до `mode main`. Тут клавіші можуть бути без модифікатора, як `esc` чи `r`."
            )),
        ConfigOption(
            key: "[[on-window-detected]]", type: Localized(en: "list of tables", uk: "список таблиць"),
            defaultValue: "",
            summary: Localized(
                en:
                    "A rule for new windows: conditions `if.app-id` (bundle ID), `if.app-name-regex-substring`, `if.window-title-regex-substring` and `if.workspace`, all of which must hold, and `run`, either `move-node-to-workspace <name>` to open them on that workspace or `layout floating` to not tile them. The first matching rule applies; with `check-further-callbacks = true` the matching rules after it too.",
                uk:
                    "Правило для нових вікон: умови `if.app-id` (ідентифікатор програми), `if.app-name-regex-substring`, `if.window-title-regex-substring` і `if.workspace`, які мають справджуватися всі, та `run` — або `move-node-to-workspace <name>`, щоб відкривати їх у цьому просторі, або `layout floating`, щоб не розкладати їх. Діє перше правило, що підходить; з `check-further-callbacks = true` — і наступні, що підходять."
            )),
        ConfigOption(
            key: "on-focused-monitor-changed",
            type: Localized(
                en: "`['move-mouse monitor-lazy-center']` or `[]`",
                uk: "`['move-mouse monitor-lazy-center']` або `[]`"),
            defaultValue: "`[]`",
            summary: Localized(
                en:
                    "When a key or command moves focus to another display, move the mouse pointer to the middle of it, unless it is on that display already. Clicks never move it.",
                uk:
                    "Коли клавіша чи команда переводить фокус на інший дисплей, переносити вказівник миші в його центр, якщо він ще не на цьому дисплеї. Клацання мишею його не переносять."
            )),
        ConfigOption(
            key: "[workspace-to-monitor-force-assignment]", type: Localized(en: "table", uk: "таблиця"),
            defaultValue: "",
            summary: Localized(
                en:
                    "Pin workspaces to a display: `<workspace> = 'main'`, `'secondary'`, a number from 1 (left to right), a display name pattern, or a list of them, the first connected one wins. A pinned workspace always shows there and does not move.",
                uk:
                    "Закріплює простори за дисплеями: `<workspace> = 'main'`, `'secondary'`, номер від 1 (зліва направо), шаблон назви дисплея або їх список; діє перший під'єднаний. Закріплений простір завжди показується там і не переноситься."
            )),
        ConfigOption(
            key: "after-startup-command", type: Localized(en: "list of commands", uk: "список команд"),
            defaultValue: "`[]`",
            summary: Localized(
                en:
                    "Commands run once when VHSpaces starts managing windows, such as `exec-and-forget sketchybar`.",
                uk:
                    "Команди, що виконуються один раз, коли VHSpaces починає керувати вікнами, як-от `exec-and-forget sketchybar`."
            )),
        ConfigOption(
            key: "after-login-command", type: Localized(en: "list of commands", uk: "список команд"),
            defaultValue: "`[]`",
            summary: Localized(
                en:
                    "Commands run once, before `after-startup-command`, only when VHSpaces starts at login.",
                uk:
                    "Команди, що виконуються один раз перед `after-startup-command`, лише коли VHSpaces запускається під час входу в систему."
            )),
        ConfigOption(
            key: "exec-on-workspace-change",
            type: Localized(en: "program and arguments", uk: "програма й аргументи"),
            defaultValue: "`[]`",
            summary: Localized(
                en:
                    "A program run on every workspace change, with `VHSPACES_FOCUSED_WORKSPACE` and `VHSPACES_PREV_WORKSPACE` in its environment; stopped after 10 seconds.",
                uk:
                    "Програма, що запускається під час кожної зміни простору, з `VHSPACES_FOCUSED_WORKSPACE` і `VHSPACES_PREV_WORKSPACE` у середовищі; зупиняється через 10 секунд."
            )),
        ConfigOption(
            key: "on-focus-changed", type: Localized(en: "list of commands", uk: "список команд"),
            defaultValue: "`[]`",
            summary: Localized(
                en:
                    "Commands run whenever another window gets focus, such as `move-mouse window-lazy-center`.",
                uk:
                    "Команди, що виконуються щоразу, коли фокус переходить до іншого вікна, як-от `move-mouse window-lazy-center`."
            )),
        ConfigOption(
            key: "on-mode-changed", type: Localized(en: "list of commands", uk: "список команд"),
            defaultValue: "`[]`",
            summary: Localized(
                en:
                    "Commands run whenever the `mode` command switches the binding mode; `exec-and-forget` gets the new mode in `VHSPACES_MODE`.",
                uk:
                    "Команди, що виконуються щоразу, коли команда `mode` перемикає режим клавіш; `exec-and-forget` отримує новий режим у `VHSPACES_MODE`."
            )),
        ConfigOption(
            key: "key-mapping.preset", type: Localized(en: "text", uk: "текст"), defaultValue: "`'qwerty'`",
            summary: Localized(
                en:
                    "The keyboard layout the key names in the bindings follow: `'qwerty'`, `'dvorak'` or `'colemak'`.",
                uk:
                    "Розкладка, якій відповідають назви клавіш у прив'язках: `'qwerty'`, `'dvorak'` або `'colemak'`."
            )),
        ConfigOption(
            key: "key-mapping.key-notation-to-key-code",
            type: Localized(en: "table", uk: "таблиця"), defaultValue: "",
            summary: Localized(
                en:
                    "Your own key names, each for the key at the place of a US key name: `\"й\" = 'q'`. They work alongside the preset's.",
                uk:
                    "Ваші власні назви клавіш, кожна для клавіші на місці американської: `\"й\" = 'q'`. Діють разом із назвами розкладки."
            )),
        ConfigOption(
            key: "automatically-unhide-macos-hidden-apps",
            type: Localized(en: "true or false", uk: "true або false"), defaultValue: "`false`",
            summary: Localized(
                en:
                    "Show an app hidden with cmd-h again at once, so its windows stay in the layout. Only apps VHSpaces manages.",
                uk:
                    "Одразу знову показувати програму, приховану через cmd-h, щоб її вікна лишалися в розкладці. Лише програми, якими керує VHSpaces."
            )),
        ConfigOption(
            key: "start-at-login", type: Localized(en: "true or false", uk: "true або false"),
            defaultValue: "",
            summary: Localized(
                en: "Start VHSpaces when you log in, like Launch at Login in the menu.",
                uk: "Запускати VHSpaces під час входу в систему, як Launch at Login у меню.")),
    ]

    /// A complete config file, shown in the docs; a test checks that it parses.
    public static let example = """
        # ~/.config/vhspaces/vhspaces.toml
        config-version = 2
        persistent-workspaces = ["1", "2", "3", "S"]   # always there, in this order
        # the mouse pointer follows focus to another display
        on-focused-monitor-changed = ['move-mouse monitor-lazy-center']

        [gaps]
        inner.horizontal = 8
        inner.vertical = 8
        outer.left = 8
        outer.bottom = 8
        outer.top = 8
        outer.right = 8

        [mode.main.binding]
        alt-h = 'focus left'
        alt-l = 'focus right'
        alt-shift-h = 'move left'
        alt-shift-l = 'move right'
        alt-slash = 'layout tiles horizontal vertical'
        alt-comma = 'layout accordion horizontal vertical'
        alt-1 = 'workspace 1'
        alt-s = 'workspace S'
        alt-shift-1 = 'move-node-to-workspace 1'
        alt-shift-s = 'move-node-to-workspace S'
        alt-tab = 'workspace-back-and-forth'
        alt-shift-tab = 'move-workspace-to-monitor --wrap-around next'

        # System Settings: never tile it
        [[on-window-detected]]
        if.app-id = 'com.apple.systempreferences'
        run = 'layout floating'

        # Slack: always on workspace S
        [[on-window-detected]]
        if.app-id = 'com.tinyspeck.slackmacgap'
        run = 'move-node-to-workspace S'

        """
}
