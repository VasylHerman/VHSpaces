---
title: Configuration
description: The vhspaces.toml config file.
sidebar:
  order: 3
---

VHSpaces works without a config file. To change its settings, create
`~/.config/vhspaces/vhspaces.toml`, a [TOML](https://toml.io) file. Every option is listed in the
[Config reference](../../reference/config/).

## Reloading

VHSpaces notices when you save the file and uses it within a second. You can also choose
**Reload Config** in the menu, press `ctrl-alt-r`, or run `vhspaces reload-config`.

If the file has a mistake, VHSpaces keeps the settings it had and says what is wrong and on
which line: in the menu, in the answer to `vhspaces reload-config`, and in `vhspaces debug-state`
under `config.error`. For example:

```text
$ vhspaces reload-config
vhspaces: ~/.config/vhspaces/vhspaces.toml: line 3: unknown setting `gaps.iner`; did you mean `gaps.inner`?; keeping the previous settings
```

## Gaps

Space between windows, and between the windows and the edges of the screen, in points:

```toml
[gaps]
inner = 12
outer = 0
```

## Keys

`[bindings]` changes the [default keys](../../reference/keybindings/): give a key a different
[command](../../reference/commands/), add a key, or turn one off with `""`. The keys you do not
mention keep their defaults. The panic key `ctrl-alt-cmd-escape` cannot be changed.

```toml
[bindings]
alt-enter = "layout toggle"       # an extra key
alt-shift-space = ""              # turn a default key off
ctrl-alt-left = "focus left"      # arrows work too
ctrl-alt-right = "focus right"
```

Keys are written as modifiers and a key joined by `-`: the modifiers are `ctrl`, `alt` (Option),
`shift` and `cmd`; keys are letters, digits, names such as `slash`, `space`, `enter`, `left`,
and `f1` to `f12`.

## Rules for apps

A `[[rule]]` applies to the new windows of one app, found by its bundle ID. Find an app's bundle
ID with `vhspaces list-windows` (`app.bundleID`) or
`osascript -e 'id of app "Music"'`.

```toml
# Never tile System Settings
[[rule]]
app = "com.apple.systempreferences"
float = true

# Music always opens on workspace 9 (without switching to it)
[[rule]]
app = "com.apple.Music"
workspace = 9

# Slack on a named workspace
[[rule]]
app = "com.tinyspeck.slackmacgap"
workspace = "S"
```

A rule applies when VHSpaces first sees a window, so it does not move windows that are already
open; restart VHSpaces to apply it to them.

## Limiting VHSpaces to some apps

While trying VHSpaces out, you can let it manage only some apps, or work out the layout without
moving anything:

```toml
allow = ["com.apple.TextEdit"]
dry-run = true
```
