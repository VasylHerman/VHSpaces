// Generates the Commands reference pages from `CommandSpec.all`. A test compares them with the
// files in docs/, so `mise run check` fails when they are out of date; `mise run docs:generate`
// rewrites them.

public enum DocsLanguage: String, CaseIterable, Sendable {
    case en, uk
}

public enum CommandReference {
    /// Path of the page in the repository.
    public static func path(_ language: DocsLanguage) -> String {
        "docs/src/content/docs/\(language == .en ? "" : "uk/")reference/commands.md"
    }

    public static func markdown(_ language: DocsLanguage) -> String {
        let en = language == .en
        var lines = [
            "---",
            en ? "title: Commands" : "title: Команди",
            en
                ? "description: Every command VHSpaces understands."
                : "description: Усі команди, які розуміє VHSpaces.",
            "---",
            "",
            "<!-- Generated from Sources/VHSpacesCore/Commands/CommandSpec.swift by `mise run docs:generate`. Do not edit by hand. -->",
            "",
            en
                ? "A command is a line of words, such as `focus left`. Send one from Terminal with `vhspaces <command>`; keybindings and the config file use the same commands."
                : "Команда — це рядок слів, наприклад `focus left`. Надішліть її з Термінала командою `vhspaces <команда>`; гарячі клавіші й файл налаштувань використовують ті самі команди.",
            "",
            en ? "| Command | What it does |" : "| Команда | Що робить |",
            "| --- | --- |",
        ]
        for spec in CommandSpec.all {
            var text = en ? spec.summary.en : spec.summary.uk
            if let issue = spec.plannedIn {
                let link = "[#\(issue)](https://github.com/VasylHerman/VHSpaces/issues/\(issue))"
                text += en ? " *Planned (\(link)).*" : " *Заплановано (\(link)).*"
            }
            let usage = spec.usage.replacing("|", with: "\\|")
            lines.append("| `\(usage)` | \(text) |")
        }
        lines += [
            "",
            en ? "## Mistakes" : "## Помилки",
            "",
            en
                ? "VHSpaces refuses a command it does not understand and says why:"
                : "VHSpaces відхиляє команду, якої не розуміє, і пояснює чому (англійською):",
            "",
            "```text",
        ]
        for example in ["focsu left", "focus", "focus west", "workspace 10"] {
            var message = "?"
            do {
                _ = try Command.parse(example)
            } catch {
                message = error.description
            }
            lines.append("$ vhspaces \(example)")
            lines.append("vhspaces: \(message)")
        }
        lines += ["```", ""]
        return lines.joined(separator: "\n")
    }
}
