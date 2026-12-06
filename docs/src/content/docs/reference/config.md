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
| `[bindings]` | table |  | Keys and the commands they run, such as `alt-enter = "layout toggle"`. They change or add to the default keybindings; `""` turns a key off. |
| `[[rule]]` | list of tables |  | A rule for one app's new windows: `app` (bundle ID, required), `float = true` to not tile them, `workspace = 1-9` to open them there. |

## Example

```toml
# ~/.config/vhspaces/vhspaces.toml
[gaps]
inner = 12
outer = 4

[bindings]
alt-enter = "layout toggle"   # an extra key
alt-slash = ""                # turn a default key off

# System Settings: never tile it
[[rule]]
app = "com.apple.systempreferences"
float = true

# Music: always on workspace 9
[[rule]]
app = "com.apple.Music"
workspace = 9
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
alt-slash = "layout toggle"
alt-w = "layout accordion"
alt-e = "layout tiles"
alt-minus = "resize width -50"
alt-equal = "resize width +50"
alt-shift-minus = "resize height -50"
alt-shift-equal = "resize height +50"
alt-shift-b = "balance"
alt-shift-space = "toggle-floating"
alt-shift-r = "reload-config"
```
