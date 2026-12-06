// Generates the Config reference pages from `ConfigOption.all`, like CommandReference.

public enum ConfigReference {
    public static func path(_ language: DocsLanguage) -> String {
        "docs/src/content/docs/\(language == .en ? "" : "uk/")reference/config.md"
    }

    public static func markdown(_ language: DocsLanguage) -> String {
        let en = language == .en
        var lines = [
            "---",
            en ? "title: Config options" : "title: Параметри налаштувань",
            en
                ? "description: Every option in vhspaces.toml."
                : "description: Усі параметри у vhspaces.toml.",
            "---",
            "",
            "<!-- Generated from Sources/VHSpacesCore/Config/Config.swift by `mise run docs:generate`. Do not edit by hand. -->",
            "",
            en
                ? "The config file is `~/.config/vhspaces/vhspaces.toml`. Every option is optional; without the file VHSpaces uses the defaults. See the [Configuration guide](../../guides/configuration/) for how it is read and reloaded."
                : "Файл налаштувань — `~/.config/vhspaces/vhspaces.toml`. Усі параметри необов'язкові; без файлу VHSpaces використовує типові значення. Як файл читається й перечитується — у [посібнику з налаштування](../../guides/configuration/).",
            "",
            en ? "| Option | Type | Default | What it does |" : "| Параметр | Тип | Типово | Що робить |",
            "| --- | --- | --- | --- |",
        ]
        for option in ConfigOption.all {
            let defaultValue =
                option.defaultValue.isEmpty
                ? "" : option.defaultValue.hasPrefix("`") ? option.defaultValue : "`\(option.defaultValue)`"
            lines.append(
                "| `\(option.key)` | \(en ? option.type.en : option.type.uk) | \(defaultValue) | \(en ? option.summary.en : option.summary.uk) |"
            )
        }
        lines += [
            "",
            en ? "## Example" : "## Приклад",
            "",
            "```toml",
            ConfigOption.example.trimmingSuffix("\n"),
            "```",
            "",
            en ? "## Default keybindings" : "## Типові гарячі клавіші",
            "",
            en
                ? "`[bindings]` starts from these; the [Keybindings reference](../keybindings/) explains each."
                : "`[bindings]` починається з них; кожна пояснена в [довіднику гарячих клавіш](../keybindings/).",
            "",
            "```toml",
            "[bindings]",
        ]
        for binding in Keybinding.defaults where binding.command.spec.plannedIn == nil {
            lines.append("\(binding.keys) = \"\(binding.command)\"")
        }
        lines += ["```", ""]
        return lines.joined(separator: "\n")
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
