---
title: Config options
description: Every option in vhspaces.toml.
---

<!-- Generated from Sources/VHSpacesCore/Config/Config.swift by `mise run docs:generate`. Do not edit by hand. -->

The config file is `~/.config/vhspaces/vhspaces.toml`, in the config format common to macOS tiling window managers. Every option is optional; without the file VHSpaces uses its defaults, and a file replaces them. Settings not listed here are read and ignored. See the [Configuration guide](../../guides/configuration/) for how it is read and reloaded.

| Option | Type | Default | What it does |
| --- | --- | --- | --- |
| `config-version` | 1 or 2 | `1` | With 1, the workspaces your keys name always exist (unless `persistent-workspaces` lists them); with 2, only those in `persistent-workspaces`. |
| `persistent-workspaces` | list of names |  | The workspaces that always exist, in this order, even when empty, such as `["1", "2", "S"]`. Any other name is created when used and goes away when it is empty and not on a display. A name is up to 16 letters, digits, `-` or `_`; case does not matter. |
| `[gaps]` | numbers, 0 to 200 | `0` | Points between windows side by side (`inner.horizontal`) and stacked (`inner.vertical`), and at each edge of the screen (`outer.left`, `outer.right`, `outer.top`, `outer.bottom`). A number, or a list that differs per display: `[{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]`, where the last plain number is for the other displays. |
| `default-root-container-layout` | 'tiles' or 'accordion' | `'tiles'` | How a workspace lays out its windows when it gets its first one. `layout` keys still change it. |
| `default-root-container-orientation` | 'horizontal', 'vertical' or 'auto' | `'auto'` | Side by side, stacked, or `auto`: side by side on a display wider than tall, stacked on a taller one. |
| `accordion-padding` | number, 0 to 200 | `30` | Points each window of an accordion is shifted from the one before, so the edges of the others show. On a small screen it is less, so every window keeps most of the space. |
| `[mode.main.binding]` | table |  | Keys and the commands they run, such as `alt-h = 'focus left'`, or a list of commands run in order. These are the only keys: without a config file VHSpaces uses its default keys. |
| `[mode.<name>.binding]` | table |  | The keys of a binding mode, which `mode <name>` switches to instead of the main ones until `mode main`. Keys here may have no modifier, such as `esc` or `r`. |
| `[[on-window-detected]]` | list of tables |  | A rule for new windows: conditions `if.app-id` (bundle ID), `if.app-name-regex-substring`, `if.window-title-regex-substring` and `if.workspace`, all of which must hold, and `run`, either `move-node-to-workspace <name>` to open them on that workspace or `layout floating` to not tile them. The first matching rule applies; with `check-further-callbacks = true` the matching rules after it too. |
| `on-focused-monitor-changed` | `['move-mouse monitor-lazy-center']` or `[]` | `[]` | When a key or command moves focus to another display, move the mouse pointer to the middle of it, unless it is on that display already. Clicks never move it. |
| `[workspace-to-monitor-force-assignment]` | table |  | Pin workspaces to a display: `<workspace> = 'main'`, `'secondary'`, a number from 1 (left to right), a display name pattern, or a list of them, the first connected one wins. A pinned workspace always shows there and does not move. |
| `after-startup-command` | list of commands | `[]` | Commands run once when VHSpaces starts managing windows, such as `exec-and-forget sketchybar`. |
| `after-login-command` | list of commands | `[]` | Commands run once, before `after-startup-command`, only when VHSpaces starts at login. |
| `exec-on-workspace-change` | program and arguments | `[]` | A program run on every workspace change, with `VHSPACES_FOCUSED_WORKSPACE` and `VHSPACES_PREV_WORKSPACE` in its environment; stopped after 10 seconds. |
| `on-focus-changed` | list of commands | `[]` | Commands run whenever another window gets focus, such as `move-mouse window-lazy-center`. |
| `on-mode-changed` | list of commands | `[]` | Commands run whenever the `mode` command switches the binding mode; `exec-and-forget` gets the new mode in `VHSPACES_MODE`. |
| `key-mapping.preset` | text | `'qwerty'` | The keyboard layout the key names in the bindings follow: `'qwerty'`, `'dvorak'` or `'colemak'`. |
| `key-mapping.key-notation-to-key-code` | table |  | Your own key names, each for the key at the place of a US key name: `"й" = 'q'`. They work alongside the preset's. |
| `automatically-unhide-macos-hidden-apps` | true or false | `false` | Show an app hidden with cmd-h again at once, so its windows stay in the layout. Only apps VHSpaces manages. |
| `start-at-login` | true or false |  | Start VHSpaces when you log in, like Launch at Login in the menu. |

## Example

```toml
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
```

## Default keybindings

These keys work without a config file. To keep them with one, copy them into it; the [Keybindings reference](../keybindings/) explains each.

```toml
[mode.main.binding]
alt-h = 'focus left'
alt-j = 'focus down'
alt-k = 'focus up'
alt-l = 'focus right'
alt-shift-h = 'move left'
alt-shift-j = 'move down'
alt-shift-k = 'move up'
alt-shift-l = 'move right'
alt-1 = 'workspace 1'
alt-2 = 'workspace 2'
alt-3 = 'workspace 3'
alt-4 = 'workspace 4'
alt-5 = 'workspace 5'
alt-6 = 'workspace 6'
alt-7 = 'workspace 7'
alt-8 = 'workspace 8'
alt-9 = 'workspace 9'
alt-shift-1 = 'move-node-to-workspace 1'
alt-shift-2 = 'move-node-to-workspace 2'
alt-shift-3 = 'move-node-to-workspace 3'
alt-shift-4 = 'move-node-to-workspace 4'
alt-shift-5 = 'move-node-to-workspace 5'
alt-shift-6 = 'move-node-to-workspace 6'
alt-shift-7 = 'move-node-to-workspace 7'
alt-shift-8 = 'move-node-to-workspace 8'
alt-shift-9 = 'move-node-to-workspace 9'
ctrl-alt-shift-h = 'move-workspace-to-monitor left'
ctrl-alt-shift-j = 'move-workspace-to-monitor down'
ctrl-alt-shift-k = 'move-workspace-to-monitor up'
ctrl-alt-shift-l = 'move-workspace-to-monitor right'
alt-tab = 'workspace-back-and-forth'
alt-shift-tab = 'move-workspace-to-monitor --wrap-around next'
ctrl-alt-1 = 'summon-workspace 1'
ctrl-alt-2 = 'summon-workspace 2'
ctrl-alt-3 = 'summon-workspace 3'
ctrl-alt-4 = 'summon-workspace 4'
ctrl-alt-5 = 'summon-workspace 5'
ctrl-alt-6 = 'summon-workspace 6'
ctrl-alt-7 = 'summon-workspace 7'
ctrl-alt-8 = 'summon-workspace 8'
ctrl-alt-9 = 'summon-workspace 9'
ctrl-alt-h = 'focus-monitor left'
ctrl-alt-j = 'focus-monitor down'
ctrl-alt-k = 'focus-monitor up'
ctrl-alt-l = 'focus-monitor right'
alt-slash = 'layout tiles horizontal vertical'
alt-comma = 'layout accordion horizontal vertical'
alt-minus = 'resize smart -50'
alt-equal = 'resize smart +50'
alt-shift-minus = 'resize smart-opposite -50'
alt-shift-equal = 'resize smart-opposite +50'
ctrl-alt-b = 'balance'
alt-shift-space = 'toggle-floating'
ctrl-alt-r = 'reload-config'
```
