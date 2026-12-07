// Generates the Keybindings reference pages from `Keybinding.defaults`, like CommandReference.

public enum KeybindingReference {
    public static func path(_ language: DocsLanguage) -> String {
        "docs/src/content/docs/\(language == .en ? "" : "uk/")reference/keybindings.md"
    }

    public static func markdown(_ language: DocsLanguage) -> String {
        let en = language == .en
        var lines = [
            "---",
            en ? "title: Keybindings" : "title: Гарячі клавіші",
            en
                ? "description: The keys VHSpaces listens to and the commands they run."
                : "description: Клавіші, на які реагує VHSpaces, і команди, які вони виконують.",
            "---",
            "",
            "<!-- Generated from Sources/VHSpacesCore/Commands/Keybinding.swift by `mise run docs:generate`. Do not edit by hand. -->",
            "",
            en
                ? "These are the default keys. VHSpaces listens to them in every app while it manages windows. When you turn it off (**Enabled** in the menu, or `vhspaces disable`), the keys type as usual again. Each key runs a [command](../commands/), the same as `vhspaces <command>`."
                : "Це типові клавіші. VHSpaces реагує на них в усіх програмах, поки керує вікнами. Коли ви його вимкнете (пункт **Enabled** у меню або `vhspaces disable`), клавіші знову працюють як зазвичай. Кожна клавіша виконує [команду](../commands/), так само як `vhspaces <команда>`.",
            "",
            en
                ? "`alt` is the Option (⌥) key. Letters mean the key at that place on a US keyboard, whatever input source is selected: `alt-h` is the same key in the Ukrainian layout."
                : "`alt` — це клавіша Option (⌥). Літери означають клавішу на цьому місці американської клавіатури, яке б джерело вводу не було вибране: `alt-h` — та сама клавіша в українській розкладці.",
            "",
            en ? "| Keys | Command | What it does |" : "| Клавіші | Команда | Що робить |",
            "| --- | --- | --- |",
        ]
        for group in groups {
            let spec = group.command.spec
            var text = en ? spec.summary.en : spec.summary.uk
            if let issue = spec.plannedIn {
                let link = "[#\(issue)](https://github.com/VasylHerman/VHSpaces/issues/\(issue))"
                text += en ? " *Planned (\(link)).*" : " *Заплановано (\(link)).*"
            }
            lines.append("| \(group.keys) | `\(group.usage)` | \(text) |")
        }
        lines.append(
            "| `\(Keybinding.panic)` | | "
                + (en
                    ? "**Panic:** bring every window back on screen and quit VHSpaces. Works in every state and cannot be changed. |"
                    : "**Аварійна клавіша:** повертає всі вікна на екран і закриває VHSpaces. Працює в будь-якому стані, змінити її не можна. |")
        )
        lines += [
            "",
            en ? "## When a key does not work" : "## Якщо клавіша не працює",
            "",
            en
                ? "Another app may have taken the same keys first. VHSpaces then lists them in its menu (**Keys taken by other apps**) and in `vhspaces debug-state` under `keybindings.failed`; the other keys still work. Quit the other app or change its shortcut, then turn VHSpaces off and on again."
                : "Можливо, ці клавіші вже зайняла інша програма. Тоді VHSpaces показує їх у своєму меню (**Keys taken by other apps**) і в `vhspaces debug-state` у полі `keybindings.failed`; інші клавіші працюють. Закрийте ту програму або змініть її скорочення, а тоді вимкніть і знову ввімкніть VHSpaces.",
            "",
            en
                ? "## Changing the keys"
                : "## Зміна клавіш",
            "",
            en
                ? "These are the keys without a config file. With one, its `[mode.main.binding]` table lists every key instead: see the [Configuration guide](../../guides/configuration/#keys)."
                : "Це клавіші без файлу налаштувань. З файлом усі клавіші перелічує його таблиця `[mode.main.binding]`: див. [посібник з налаштування](../../guides/configuration/#клавіші).",
            "",
        ]
        return lines.joined(separator: "\n")
    }

    /// Rows of the table: bindings of one command with different arguments share a row, e.g.
    /// `alt-h` `alt-j` `alt-k` `alt-l` for `focus <direction>`.
    private static var groups: [(keys: String, usage: String, command: Command)] {
        var rows: [(keys: [String], usage: String, command: Command)] = []
        for binding in Keybinding.defaults {
            let spec = binding.command.spec
            // Commands whose keys differ by more than a direction or number get a row each.
            let ownRow =
                spec.arguments.isEmpty || ["layout", "resize"].contains(spec.name)
                || binding.command.arguments == ["next"]
            let usage = ownRow ? binding.command.description : spec.usage
            if let index = rows.firstIndex(where: {
                $0.usage == usage && $0.command.name == binding.command.name
            }) {
                rows[index].keys.append(binding.keys.description)
            } else {
                rows.append(([binding.keys.description], usage, binding.command))
            }
        }
        return rows.map { row in
            let keys =
                row.keys.count > 4
                ? "`\(row.keys[0])` … `\(row.keys[row.keys.count - 1])`"
                : row.keys.map { "`\($0)`" }.joined(separator: " ")
            return (keys, row.usage.replacing("|", with: "\\|"), row.command)
        }
    }
}
