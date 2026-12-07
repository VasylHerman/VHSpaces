---
title: Config options
description: Every option in vhspaces.toml.
---

<!-- Generated from Sources/VHSpacesCore/Config/Config.swift by `mise run docs:generate`. Do not edit by hand. -->

The config file is `~/.config/vhspaces/vhspaces.toml`. Every option is optional; without the file VHSpaces uses the defaults. See the [Configuration guide](../../guides/configuration/) for how it is read and reloaded.

| Option | Type | Default | What it does |
| --- | --- | --- | --- |
| `gaps.inner` | number, 0 to 200 | `8` | Points between neighbouring windows. |
| `gaps.outer` | number, 0 to 200 | `8` | Points between the windows and the edges of the screen. |
| `allow` | list of bundle IDs | `[]` | Manage only these apps' windows, such as `["com.apple.TextEdit"]`. Empty: every app. |
| `dry-run` | true or false | `false` | Work out the layout but never move a window. For trying VHSpaces out. |
| `workspaces` | list of names | `["1", …, "9"]` | The workspaces that always exist, in this order, even when empty, such as `["1", "2", "S"]`. Any other name is created when used and goes away when it is empty and not on a display. A name is up to 16 letters, digits, `-` or `_`; case does not matter. |
| `[bindings]` | table |  | Keys and the commands they run, such as `alt-enter = "layout toggle"`. They change or add to the default keybindings; `""` turns a key off. |
| `[[rule]]` | list of tables |  | A rule for one app's new windows: `app` (bundle ID, required), `float = true` to not tile them, `workspace = "S"` (or a number) to open them on that workspace. |

## Example

```toml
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
```

## Default keybindings

`[bindings]` starts from these; the [Keybindings reference](../keybindings/) explains each.

```toml
[bindings]
alt-h = "focus left"
alt-j = "focus down"
alt-k = "focus up"
alt-l = "focus right"
alt-shift-h = "move left"
alt-shift-j = "move down"
alt-shift-k = "move up"
alt-shift-l = "move right"
alt-1 = "workspace 1"
alt-2 = "workspace 2"
alt-3 = "workspace 3"
alt-4 = "workspace 4"
alt-5 = "workspace 5"
alt-6 = "workspace 6"
alt-7 = "workspace 7"
alt-8 = "workspace 8"
alt-9 = "workspace 9"
alt-shift-1 = "move-node-to-workspace 1"
alt-shift-2 = "move-node-to-workspace 2"
alt-shift-3 = "move-node-to-workspace 3"
alt-shift-4 = "move-node-to-workspace 4"
alt-shift-5 = "move-node-to-workspace 5"
alt-shift-6 = "move-node-to-workspace 6"
alt-shift-7 = "move-node-to-workspace 7"
alt-shift-8 = "move-node-to-workspace 8"
alt-shift-9 = "move-node-to-workspace 9"
ctrl-alt-shift-h = "move-workspace-to-display left"
ctrl-alt-shift-j = "move-workspace-to-display down"
ctrl-alt-shift-k = "move-workspace-to-display up"
ctrl-alt-shift-l = "move-workspace-to-display right"
alt-tab = "workspace-back-and-forth"
alt-shift-tab = "move-workspace-to-display next"
ctrl-alt-1 = "summon-workspace 1"
ctrl-alt-2 = "summon-workspace 2"
ctrl-alt-3 = "summon-workspace 3"
ctrl-alt-4 = "summon-workspace 4"
ctrl-alt-5 = "summon-workspace 5"
ctrl-alt-6 = "summon-workspace 6"
ctrl-alt-7 = "summon-workspace 7"
ctrl-alt-8 = "summon-workspace 8"
ctrl-alt-9 = "summon-workspace 9"
ctrl-alt-h = "focus-display left"
ctrl-alt-j = "focus-display down"
ctrl-alt-k = "focus-display up"
ctrl-alt-l = "focus-display right"
alt-slash = "layout tiles horizontal vertical"
alt-comma = "layout accordion horizontal vertical"
alt-minus = "resize width -50"
alt-equal = "resize width +50"
alt-shift-minus = "resize height -50"
alt-shift-equal = "resize height +50"
ctrl-alt-b = "balance"
alt-shift-space = "toggle-floating"
ctrl-alt-r = "reload-config"
```
