// The description of every command: syntax, summary in English and Ukrainian, and whether it
// works yet. It drives the parser, its error messages, `vhspaces --help` and the generated
// Commands reference (docs/src/content/docs/reference/commands.md and its uk/ twin).

/// Text in every language of the docs. The app itself is English only.
public struct Localized: Hashable, Sendable {
    public var en: String
    public var uk: String

    public init(en: String, uk: String) {
        self.en = en
        self.uk = uk
    }
}

public struct ArgumentSpec: Hashable, Sendable {
    public var name: String
    public var values: [String]
    /// Short forms for long lists of numbers: `1-9` in the usage, `a number from 1 to 9`.
    public var range: ClosedRange<Int>?
    /// A signed amount such as `+50` or `-50`, any whole number but zero.
    public var isAmount: Bool
    /// A workspace name such as `1` or `S`.
    public var isWorkspaceName: Bool
    /// One or more values; only the last argument can be.
    public var isVariadic: Bool
    /// Any text: the rest of the line, such as a shell command.
    public var isText: Bool

    public init(
        name: String, values: [String], range: ClosedRange<Int>? = nil, isAmount: Bool = false,
        isWorkspaceName: Bool = false, isVariadic: Bool = false, isText: Bool = false
    ) {
        self.isText = isText
        self.name = name
        self.values = values
        self.range = range
        self.isAmount = isAmount
        self.isWorkspaceName = isWorkspaceName
        self.isVariadic = isVariadic
    }

    /// `left|right|up|down`, `1-9`, `name` or `+N|-N`
    public var placeholder: String {
        if let range { return (values + ["\(range.lowerBound)-\(range.upperBound)"]).joined(separator: "|") }
        if isAmount { return "+N|-N" }
        if isWorkspaceName { return "name" }
        if isText { return name }
        return values.joined(separator: "|")
    }

    /// `left, right, up or down`, or `a number from 1 to 9`
    public var choices: String {
        if let range {
            return values.map { "\($0), " }.joined()
                + "a number from \(range.lowerBound) to \(range.upperBound)"
        }
        if isAmount { return "a number of points such as +50 or -50" }
        if isText { return "any \(name)" }
        if isWorkspaceName {
            return "a name of up to \(WorkspaceName.maxLength) letters, digits, - or _, such as 1 or S"
        }
        guard values.count > 1, let last = values.last else { return values.first ?? "" }
        return values.dropLast().joined(separator: ", ") + " or " + last
    }

    /// Whether the word is a valid value of this argument.
    public func accepts(_ word: String) -> Bool {
        if let range, let number = Int(word) { return range.contains(number) }
        if range != nil { return values.contains(word) }
        if isAmount { return Self.amount(word) != nil }
        if isWorkspaceName { return WorkspaceName.isValid(word) }
        if isText { return true }
        return values.contains(word)
    }

    /// The value of a signed amount, if the word is one: `+50`, `-50` or `50`, not zero.
    static func amount(_ word: String) -> Int? {
        guard let value = Int(word), value != 0, abs(value) <= 100_000 else { return nil }
        return value
    }

    static let boundaries = ArgumentSpec(
        name: "--boundaries", values: FocusBoundaries.allCases.map(\.rawValue))
    static let boundariesAction = ArgumentSpec(
        name: "--boundaries-action", values: FocusBoundariesAction.allCases.map(\.rawValue))
    /// Only for the error message: `on` and `off` are written as flags, both optional.
    static let onOff = ArgumentSpec(name: "state", values: ["on", "off"])
    static let direction = ArgumentSpec(name: "direction", values: Direction.allCases.map(\.rawValue))
    static let workspace = ArgumentSpec(name: "workspace", values: [], isWorkspaceName: true)
    static let shellCommand = ArgumentSpec(name: "shell command", values: [], isVariadic: true, isText: true)
    static let mouseTarget = ArgumentSpec(
        name: "target", values: MouseTarget.allCases.map(\.rawValue))
    static let mode = ArgumentSpec(name: "mode", values: [], isWorkspaceName: true)
    static let callback = ArgumentSpec(name: "callback", values: ["on-window-detected"])
    static let display = ArgumentSpec(
        name: "display", values: Direction.allCases.map(\.rawValue) + ["next", "prev"])
    static let layout = ArgumentSpec(
        name: "layout",
        values: ["h", "v", "horizontal", "vertical", "toggle", "accordion", "tiles", "floating", "tiling"],
        isVariadic: true)
    static let dimension = ArgumentSpec(name: "dimension", values: ResizeDimension.allCases.map(\.rawValue))
    static let amount = ArgumentSpec(name: "amount", values: [], isAmount: true)
}

public struct CommandSpec: Hashable, Sendable {
    public var name: String
    public var arguments: [ArgumentSpec]
    public var summary: Localized
    /// The issue that implements it, while it is planned; nil when it works.
    public var plannedIn: Int?
    /// Options such as `--wrap-around`, written before the arguments.
    public var flags: [String]
    /// Options with a value, such as `--boundaries workspace`; the name is the option.
    public var options: [ArgumentSpec] = []

    public init(
        name: String, arguments: [ArgumentSpec], summary: Localized, plannedIn: Int? = nil,
        flags: [String] = []
    ) {
        self.name = name
        self.arguments = arguments
        self.flags = flags
        self.summary = summary
        self.plannedIn = plannedIn
    }

    public init(name: String, arguments: [ArgumentSpec], flags: [String], summary: Localized) {
        self.init(name: name, arguments: arguments, summary: summary, flags: flags)
    }

    public init(
        name: String, arguments: [ArgumentSpec], flags: [String] = [], summary: Localized,
        options: [ArgumentSpec]
    ) {
        self.init(name: name, arguments: arguments, summary: summary, flags: flags)
        self.options = options
    }

    /// `focus <left|right|up|down>`
    public var usage: String {
        ([name] + flags.map { "[\($0)]" }
            + options.map { "[\($0.name) \($0.isText ? "<text>" : $0.placeholder)]" }
            + arguments.map { "<\($0.placeholder)>" + ($0.isVariadic ? "..." : "") })
            .joined(separator: " ")
    }

    public static let all: [CommandSpec] = [
        CommandSpec(
            name: "focus", arguments: [.direction],
            summary: Localized(
                en:
                    "Focus the nearest window in that direction, on the next display at the edge of this one (the display itself when its workspace is empty). Past the last display it does nothing. `--boundaries workspace` keeps focus on the current workspace; `--boundaries-action` says what happens with no window that way: `stop` (the default), `fail`, or wrap around to the far side of the workspace or of all displays.",
                uk:
                    "Переводить фокус на найближче вікно в цьому напрямку, на краю дисплея — на сусідньому дисплеї (на сам дисплей, якщо його простір порожній). За останнім дисплеєм нічого не робить. `--boundaries workspace` лишає фокус у поточному просторі; `--boundaries-action` каже, що робити, коли вікна в тому напрямку немає: `stop` (типово), `fail` або перейти по колу на інший бік простору чи всіх дисплеїв."
            ),
            options: [.boundaries, .boundariesAction]),
        CommandSpec(
            name: "move", arguments: [.direction],
            summary: Localized(
                en:
                    "Move the focused window in that direction: swap it with the window next to it, move it into the container next to it, or move it out of its own container. At the edge of a display it goes to the next display, and focus goes with it.",
                uk:
                    "Переміщує вікно у фокусі в цьому напрямку: міняє його місцями із сусіднім вікном, переносить у сусідній контейнер або виносить зі свого контейнера. На краю дисплея переносить його на сусідній дисплей разом із фокусом."
            )),
        CommandSpec(
            name: "workspace", arguments: [.workspace], flags: ["--wrap-around"],
            summary: Localized(
                en:
                    "Switch to that workspace: focus its display if it is shown, or show it on the focused display. A name such as `1` or `S`; a new name creates the workspace. `next` and `prev` go to the workspace after or before this one in the menu's list (`--wrap-around` goes round).",
                uk:
                    "Перемикає на цей робочий простір: фокусує його дисплей, якщо простір уже показано, або показує його на дисплеї у фокусі. Назва на зразок `1` чи `S`; нова назва створює простір. `next` і `prev` переходять до простору після чи перед цим у списку меню (`--wrap-around` іде по колу)."
            )),
        CommandSpec(
            name: "workspace-back-and-forth", arguments: [],
            summary: Localized(
                en:
                    "Switch to the workspace that was current before this one; again to come back. On another display, focus goes there.",
                uk:
                    "Перемикає на робочий простір, який був поточним перед цим; ще раз — щоб повернутися. Якщо він на іншому дисплеї, фокус переходить туди."
            )),
        CommandSpec(
            name: "move-node-to-workspace", arguments: [.workspace],
            flags: ["--focus-follows-window", "--wrap-around"],
            summary: Localized(
                en:
                    "Send the focused window to that workspace, or to the `next` or `prev` one in the menu's list (`--wrap-around` goes round). With `--focus-follows-window` focus goes with it.",
                uk:
                    "Надсилає вікно у фокусі на цей робочий простір або на наступний (`next`) чи попередній (`prev`) у списку меню (`--wrap-around` іде по колу). З `--focus-follows-window` фокус іде разом із ним."
            )),
        CommandSpec(
            name: "move-workspace-to-monitor", arguments: [.display],
            summary: Localized(
                en:
                    "Move the current workspace to the display in that direction, or the next or previous one left to right (`next`, `prev`), and keep it current. With `--wrap-around`, `next` on the last display goes to the first (and `prev` the other way). The workspace that display showed is hidden; the display left behind shows the first empty workspace.",
                uk:
                    "Переносить поточний робочий простір на дисплей у цьому напрямку або на наступний чи попередній зліва направо (`next`, `prev`), і простір лишається поточним. З `--wrap-around` `next` на останньому дисплеї веде на перший (а `prev` — навпаки). Простір, який показував той дисплей, ховається; дисплей, з якого його забрали, показує перший порожній простір."
            ), flags: ["--wrap-around"]),
        CommandSpec(
            name: "summon-workspace", arguments: [.workspace],
            summary: Localized(
                en:
                    "Bring that workspace to the display with focus and switch to it. If another display shows it, that display gets the first empty workspace. With one display, the same as `workspace`.",
                uk:
                    "Переносить цей робочий простір на дисплей у фокусі й перемикає на нього. Якщо його показує інший дисплей, той отримує перший порожній простір. З одним дисплеєм — те саме, що `workspace`."
            )),
        CommandSpec(
            name: "focus-monitor", arguments: [.display],
            summary: Localized(
                en:
                    "Focus the display in that direction, or the next or previous one left to right (`next`, `prev`; `--wrap-around` goes round): its workspace becomes the current one, also when it has no windows.",
                uk:
                    "Переводить фокус на дисплей у цьому напрямку або на наступний чи попередній зліва направо (`next`, `prev`; з `--wrap-around` — по колу): його простір стає поточним, навіть якщо в ньому немає вікон."
            ), flags: ["--wrap-around"]),
        CommandSpec(
            name: "layout", arguments: [.layout],
            summary: Localized(
                en:
                    "Arrange the focused window and its siblings side by side (`h`, `horizontal`), stacked (`v`, `vertical`), or switch between the two (`toggle`). `accordion` puts them on top of each other, each shifted a little so the edges of the others show; `tiles` lays them out again. An accordion stays one when its direction changes. `floating` takes the window out of the tiling, `tiling` puts it back. With several values, the windows take the first one they do not have yet: `layout tiles horizontal vertical` goes from an accordion to tiles, then switches between side by side and stacked.",
                uk:
                    "Розкладає вікно у фокусі та його сусідів поруч (`h`, `horizontal`), одне над одним (`v`, `vertical`) або перемикає між цими варіантами (`toggle`). `accordion` кладе їх одне на одне, кожне трохи зсунуте, щоб було видно краї інших; `tiles` знову розкладає їх. Акордеон лишається акордеоном, коли змінюється його напрямок. `floating` виймає вікно з розкладки, `tiling` повертає його. З кількома значеннями вікна отримують перше, якого в них ще немає: `layout tiles horizontal vertical` перетворює акордеон на плитки, а далі перемикає між «поруч» і «одне над одним»."
            )
        ),
        CommandSpec(
            name: "resize", arguments: [.dimension, .amount],
            summary: Localized(
                en:
                    "Make the focused window wider or taller (`+N`), or narrower or shorter (`-N`), by N points. `smart` resizes along its container's direction (width among windows side by side, height among stacked ones), `smart-opposite` across it. The space comes from the windows next to it. When the window fills that dimension, its container is resized instead.",
                uk:
                    "Робить вікно у фокусі ширшим чи вищим (`+N`) або вужчим чи нижчим (`-N`) на N точок. `smart` змінює розмір уздовж напрямку його контейнера (ширину серед вікон поруч, висоту серед вікон одне над одним), `smart-opposite` — упоперек. Місце береться в сусідніх вікон. Якщо вікно вже займає всю ширину чи висоту, змінюється розмір його контейнера."
            )),
        CommandSpec(
            name: "run-callback", arguments: [.callback],
            summary: Localized(
                en:
                    "Apply the window rules (`[[on-window-detected]]`) again, as if the focused window had just opened, or every window with `--for-every-window`: each goes to its rule's workspace, or floats. Windows no rule matches stay where they are.",
                uk:
                    "Знову застосовує правила для вікон (`[[on-window-detected]]`), ніби вікно у фокусі щойно відкрилося, або всі вікна з `--for-every-window`: кожне йде в простір свого правила чи стає плаваючим. Вікна, яких не стосується жодне правило, лишаються на місці."
            ), flags: ["--for-every-window"]),
        CommandSpec(
            name: "balance", arguments: [],
            summary: Localized(
                en: "Give the windows of the current workspace equal sizes again.",
                uk: "Знову робить вікна поточного робочого простору однакового розміру.")),
        CommandSpec(
            name: "toggle-floating", arguments: [],
            summary: Localized(
                en: "Take the focused window out of the tiling, or put it back.",
                uk: "Виймає вікно у фокусі з розкладки або повертає його назад.")),
        CommandSpec(
            name: "join-with", arguments: [.direction],
            summary: Localized(
                en:
                    "Put the focused window and its neighbour in that direction into a new container of the opposite orientation: two windows side by side end up stacked in their place.",
                uk:
                    "Кладе вікно у фокусі та його сусіда в цьому напрямку в новий контейнер протилежної орієнтації: два вікна поруч стають одне над одним на своєму місці."
            )),
        CommandSpec(
            name: "flatten-workspace-tree", arguments: [],
            summary: Localized(
                en: "Remove every nested container of the current workspace: its windows end up in one row.",
                uk:
                    "Прибирає всі вкладені контейнери поточного робочого простору: його вікна стають в один ряд."
            )),
        CommandSpec(
            name: "close-all-windows-but-current", arguments: [],
            summary: Localized(
                en:
                    "Close every window of the current workspace but the focused one, like clicking their close buttons.",
                uk: "Закриває всі вікна поточного робочого простору, крім вікна у фокусі, як кнопка закриття."
            )),
        CommandSpec(
            name: "mode", arguments: [.mode],
            summary: Localized(
                en:
                    "Switch the keys to those of a binding mode, `[mode.<name>.binding]` in the config; `mode main` switches back.",
                uk:
                    "Перемикає клавіші на клавіші режиму, `[mode.<name>.binding]` у налаштуваннях; `mode main` повертає основні."
            )),
        CommandSpec(
            name: "move-node-to-monitor", arguments: [.display],
            flags: ["--focus-follows-window", "--wrap-around"],
            summary: Localized(
                en:
                    "Send the focused window to the workspace on another display: by direction, or the next or previous one left to right (`--wrap-around` goes round). With `--focus-follows-window` focus goes with it.",
                uk:
                    "Надсилає вікно у фокусі в простір іншого дисплея: за напрямком або наступного чи попереднього зліва направо (`--wrap-around` іде по колу). З `--focus-follows-window` фокус іде разом із ним."
            )),
        CommandSpec(
            name: "swap", arguments: [.direction],
            summary: Localized(
                en:
                    "Swap the focused window with its neighbour in that direction: each takes the other's place and size.",
                uk:
                    "Міняє вікно у фокусі місцями із сусідом у цьому напрямку: кожне займає місце й розмір іншого."
            )),
        CommandSpec(
            name: "close", arguments: [], flags: ["--quit-if-last-window"],
            summary: Localized(
                en:
                    "Close the focused window, like its close button. With `--quit-if-last-window`, quit the app when it was its last window.",
                uk:
                    "Закриває вікно у фокусі, як кнопка закриття. З `--quit-if-last-window` завершує програму, якщо це було її останнє вікно."
            )),
        CommandSpec(
            name: "focus-back-and-forth", arguments: [],
            summary: Localized(
                en: "Focus the window that had focus before this one, also on another workspace.",
                uk: "Переводить фокус на вікно, яке мало його перед цим, навіть в іншому просторі."
            )),
        CommandSpec(
            name: "fullscreen", arguments: [], flags: ["on", "off", "--no-outer-gaps"],
            summary: Localized(
                en:
                    "Make the focused window fill its display, over the gaps, or put it back in the layout; without `on` or `off` it toggles. With `--no-outer-gaps` it covers the outer gaps too. The other windows keep their places behind it.",
                uk:
                    "Розгортає вікно у фокусі на весь дисплей, поверх проміжків, або повертає його в розкладку; без `on` чи `off` перемикає. З `--no-outer-gaps` воно закриває й зовнішні проміжки. Інші вікна лишаються на своїх місцях за ним."
            )),
        CommandSpec(
            name: "macos-native-fullscreen", arguments: [], flags: ["on", "off"],
            summary: Localized(
                en:
                    "Put the focused window into macOS fullscreen in its own Space, like the green button, or take it out; without `on` or `off` it toggles. VHSpaces leaves such windows alone.",
                uk:
                    "Вмикає для вікна у фокусі повноекранний режим macOS в окремому просторі, як зелена кнопка, або вимикає його; без `on` чи `off` перемикає. VHSpaces не чіпає такі вікна."
            )),
        CommandSpec(
            name: "exec-and-forget", arguments: [.shellCommand],
            summary: Localized(
                en:
                    "Run a shell command with `/bin/bash -c` and do not wait for it, e.g. `exec-and-forget open -a Mail`. Homebrew's folders are on its `PATH`.",
                uk:
                    "Запускає команду оболонки через `/bin/bash -c` і не чекає на неї, наприклад `exec-and-forget open -a Mail`. Теки Homebrew є в її `PATH`."
            )),
        CommandSpec(
            name: "move-mouse", arguments: [.mouseTarget],
            summary: Localized(
                en:
                    "Move the mouse pointer to the middle of the display with focus (`monitor-lazy-center`) or of the focused window (`window-lazy-center`), unless it is there already.",
                uk:
                    "Переносить вказівник миші в центр дисплея з фокусом (`monitor-lazy-center`) або вікна у фокусі (`window-lazy-center`), якщо він ще не там."
            )),
        CommandSpec(
            name: "reload-config", arguments: [],
            summary: Localized(
                en: "Read the config file again.",
                uk: "Заново читає файл налаштувань.")),
        CommandSpec(
            name: "enable", arguments: [],
            summary: Localized(
                en: "Start managing windows again, like **Enabled** in the menu.",
                uk: "Знову вмикає керування вікнами, як пункт **Enabled** у меню.")),
        CommandSpec(
            name: "disable", arguments: [],
            summary: Localized(
                en: "Stop managing windows and bring every window back on screen. VHSpaces keeps running.",
                uk: "Вимикає керування вікнами й повертає всі вікна на екран. VHSpaces продовжує працювати.")),
        CommandSpec(
            name: "restore-windows", arguments: [],
            summary: Localized(
                en: "Bring every managed window that is off screen back.",
                uk: "Повертає на екран усі керовані вікна, що опинилися за його межами.")),
        CommandSpec(
            name: "debug-state", arguments: [],
            summary: Localized(
                en:
                    "Print the window manager's state as JSON: tree, windows and their frames, focus, settings.",
                uk:
                    "Виводить стан віконного менеджера у JSON: дерево, вікна та їхні рамки, фокус, налаштування."
            )),
        CommandSpec(
            name: "list-windows", arguments: [], flags: ["--all", "--focused", "--json"],
            summary: Localized(
                en:
                    "Without options, print every window VHSpaces sees as JSON, with `managed: true` for the windows it manages and `floating: true` for those it does not tile. With `--all`, `--focused` or `--workspace` (a name, `focused` or `visible`), print the windows it manages there, one per line in `--format` or as `--json`.",
                uk:
                    "Без параметрів виводить у JSON усі вікна, які бачить VHSpaces; у тих, якими він керує, `managed: true`, а в тих, які він не розкладає, `floating: true`. З `--all`, `--focused` чи `--workspace` (назва, `focused` або `visible`) виводить вікна, якими він там керує, по одному в рядку у форматі `--format` або як `--json`."
            ),
            options: [.windowWorkspace, .format]),
        CommandSpec(
            name: "list-workspaces", arguments: [], flags: ["--all", "--focused", "--json"],
            summary: Localized(
                en:
                    "Print the workspaces of the menu's list, one name per line: `--all` (the default), the `--focused` one, or those of a display with `--monitor`; `--empty` and `--visible` filter them.",
                uk:
                    "Виводить робочі простори зі списку меню, по назві в рядку: `--all` (типово), той, що у `--focused`, або простори дисплея з `--monitor`; `--empty` і `--visible` їх фільтрують."
            ),
            options: [.monitor, .empty, .visible, .format]),
        CommandSpec(
            name: "list-monitors", arguments: [], flags: ["--focused", "--json"],
            summary: Localized(
                en:
                    "Print the displays, numbered left to right as in the config, with their names: all of them or the `--focused` one.",
                uk:
                    "Виводить дисплеї, пронумеровані зліва направо, як у налаштуваннях, з їхніми назвами: усі або той, що у `--focused`."
            ),
            options: [.format]),
        CommandSpec(
            name: "subscribe", arguments: [.event],
            summary: Localized(
                en:
                    "Keep the connection open and print one JSON line per event: `workspace-changed`, `focus-changed`, `mode-changed`, or `all`. The first lines give the current state, so a status bar starts right. Ends when VHSpaces quits.",
                uk:
                    "Лишає з’єднання відкритим і виводить по рядку JSON на кожну подію: `workspace-changed`, `focus-changed`, `mode-changed` або `all`. Перші рядки дають поточний стан, тож панель стану одразу показує правильне. Завершується, коли VHSpaces виходить."
            )),
        CommandSpec(
            name: "ping", arguments: [],
            summary: Localized(
                en: "Check that VHSpaces is running and print its version.",
                uk: "Перевіряє, що VHSpaces запущено, і виводить його версію.")),
    ]

    public static func named(_ name: String) -> CommandSpec? {
        all.first { $0.name == name }
    }

    /// The command name closest to a mistyped one, if any is close enough to be a typo.
    static func closestName(to word: String) -> String? {
        let scored = all.map { ($0.name, editDistance(word.lowercased(), $0.name)) }
        guard let best = scored.min(by: { $0.1 < $1.1 }) else { return nil }
        let prefix = all.first { $0.name.hasPrefix(word.lowercased()) && word.count >= 3 }
        if let prefix { return prefix.name }
        return best.1 <= max(2, word.count / 3) ? best.0 : nil
    }

    /// Levenshtein distance.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = current
        }
        return previous[b.count]
    }
}
