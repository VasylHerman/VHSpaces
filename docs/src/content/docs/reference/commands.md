---
title: Commands
description: Every command VHSpaces understands.
---

<!-- Generated from Sources/VHSpacesCore/Commands/CommandSpec.swift by `mise run docs:generate`. Do not edit by hand. -->

A command is a line of words, such as `focus left`. Send one from Terminal with `vhspaces <command>`; keybindings and the config file use the same commands.

| Command | What it does |
| --- | --- |
| `focus [--boundaries workspace\|all-monitors-outer-frame] [--boundaries-action stop\|fail\|wrap-around-the-workspace\|wrap-around-all-monitors] <left\|right\|up\|down>` | Focus the nearest window in that direction, on the next display at the edge of this one (the display itself when its workspace is empty). Past the last display it does nothing. `--boundaries workspace` keeps focus on the current workspace; `--boundaries-action` says what happens with no window that way: `stop` (the default), `fail`, or wrap around to the far side of the workspace or of all displays. |
| `move <left\|right\|up\|down>` | Move the focused window in that direction: swap it with the window next to it, move it into the container next to it, or move it out of its own container. At the edge of a display it goes to the next display, and focus goes with it. |
| `workspace [--wrap-around] <name>` | Switch to that workspace: focus its display if it is shown, or show it on the focused display. A name such as `1` or `S`; a new name creates the workspace. `next` and `prev` go to the workspace after or before this one in the menu's list (`--wrap-around` goes round). |
| `workspace-back-and-forth` | Switch to the workspace that was current before this one; again to come back. On another display, focus goes there. |
| `move-node-to-workspace [--focus-follows-window] [--wrap-around] <name>` | Send the focused window to that workspace, or to the `next` or `prev` one in the menu's list (`--wrap-around` goes round). With `--focus-follows-window` focus goes with it. |
| `move-workspace-to-monitor [--wrap-around] <left\|right\|up\|down\|next\|prev>` | Move the current workspace to the display in that direction, or the next or previous one left to right (`next`, `prev`), and keep it current. With `--wrap-around`, `next` on the last display goes to the first (and `prev` the other way). The workspace that display showed is hidden; the display left behind shows the first empty workspace. |
| `summon-workspace <name>` | Bring that workspace to the display with focus and switch to it. If another display shows it, that display gets the first empty workspace. With one display, the same as `workspace`. |
| `focus-monitor [--wrap-around] <left\|right\|up\|down\|next\|prev>` | Focus the display in that direction, or the next or previous one left to right (`next`, `prev`; `--wrap-around` goes round): its workspace becomes the current one, also when it has no windows. |
| `layout <h\|v\|horizontal\|vertical\|toggle\|accordion\|tiles\|floating\|tiling>...` | Arrange the focused window and its siblings side by side (`h`, `horizontal`), stacked (`v`, `vertical`), or switch between the two (`toggle`). `accordion` puts them on top of each other, each shifted a little so the edges of the others show; `tiles` lays them out again. An accordion stays one when its direction changes. `floating` takes the window out of the tiling, `tiling` puts it back. With several values, the windows take the first one they do not have yet: `layout tiles horizontal vertical` goes from an accordion to tiles, then switches between side by side and stacked. |
| `resize <width\|height\|smart\|smart-opposite> <+N\|-N>` | Make the focused window wider or taller (`+N`), or narrower or shorter (`-N`), by N points. `smart` resizes along its container's direction (width among windows side by side, height among stacked ones), `smart-opposite` across it. The space comes from the windows next to it. When the window fills that dimension, its container is resized instead. |
| `run-callback [--for-every-window] <on-window-detected>` | Apply the window rules (`[[on-window-detected]]`) again, as if the focused window had just opened, or every window with `--for-every-window`: each goes to its rule's workspace, or floats. Windows no rule matches stay where they are. |
| `balance` | Give the windows of the current workspace equal sizes again. |
| `toggle-floating` | Take the focused window out of the tiling, or put it back. |
| `join-with <left\|right\|up\|down>` | Put the focused window and its neighbour in that direction into a new container of the opposite orientation: two windows side by side end up stacked in their place. |
| `flatten-workspace-tree` | Remove every nested container of the current workspace: its windows end up in one row. |
| `close-all-windows-but-current` | Close every window of the current workspace but the focused one, like clicking their close buttons. |
| `mode <name>` | Switch the keys to those of a binding mode, `[mode.<name>.binding]` in the config; `mode main` switches back. |
| `move-node-to-monitor [--focus-follows-window] [--wrap-around] <left\|right\|up\|down\|next\|prev>` | Send the focused window to the workspace on another display: by direction, or the next or previous one left to right (`--wrap-around` goes round). With `--focus-follows-window` focus goes with it. |
| `swap <left\|right\|up\|down>` | Swap the focused window with its neighbour in that direction: each takes the other's place and size. |
| `close [--quit-if-last-window]` | Close the focused window, like its close button. With `--quit-if-last-window`, quit the app when it was its last window. |
| `focus-back-and-forth` | Focus the window that had focus before this one, also on another workspace. |
| `fullscreen [on] [off] [--no-outer-gaps]` | Make the focused window fill its display, over the gaps, or put it back in the layout; without `on` or `off` it toggles. With `--no-outer-gaps` it covers the outer gaps too. The other windows keep their places behind it. |
| `macos-native-fullscreen [on] [off]` | Put the focused window into macOS fullscreen in its own Space, like the green button, or take it out; without `on` or `off` it toggles. VHSpaces leaves such windows alone. |
| `exec-and-forget <shell command>...` | Run a shell command with `/bin/bash -c` and do not wait for it, e.g. `exec-and-forget open -a Mail`. Homebrew's folders are on its `PATH`. |
| `move-mouse <monitor-lazy-center\|window-lazy-center>` | Move the mouse pointer to the middle of the display with focus (`monitor-lazy-center`) or of the focused window (`window-lazy-center`), unless it is there already. |
| `reload-config` | Read the config file again. |
| `enable` | Start managing windows again, like **Enabled** in the menu. |
| `disable` | Stop managing windows and bring every window back on screen. VHSpaces keeps running. |
| `restore-windows` | Bring every managed window that is off screen back. |
| `debug-state` | Print the window manager's state as JSON: tree, windows and their frames, focus, settings. |
| `list-windows [--all] [--focused] [--json] [--workspace name] [--format <text>]` | Without options, print every window VHSpaces sees as JSON, with `managed: true` for the windows it manages and `floating: true` for those it does not tile. With `--all`, `--focused` or `--workspace` (a name, `focused` or `visible`), print the windows it manages there, one per line in `--format` or as `--json`. |
| `list-workspaces [--all] [--focused] [--json] [--monitor focused\|all\|1-9] [--empty yes\|no] [--visible yes\|no] [--format <text>]` | Print the workspaces of the menu's list, one name per line: `--all` (the default), the `--focused` one, or those of a display with `--monitor`; `--empty` and `--visible` filter them. |
| `list-monitors [--focused] [--json] [--format <text>]` | Print the displays, numbered left to right as in the config, with their names: all of them or the `--focused` one. |
| `subscribe <workspace-changed\|focus-changed\|mode-changed\|all>...` | Keep the connection open and print one JSON line per event: `workspace-changed`, `focus-changed`, `mode-changed`, or `all`. The first lines give the current state, so a status bar starts right. Ends when VHSpaces quits. |
| `ping` | Check that VHSpaces is running and print its version. |

## Mistakes

VHSpaces refuses a command it does not understand and says why:

```text
$ vhspaces focsu left
vhspaces: unknown command 'focsu'; did you mean 'focus'?
$ vhspaces focus
vhspaces: focus takes 1 argument, got 0; usage: focus [--boundaries workspace|all-monitors-outer-frame] [--boundaries-action stop|fail|wrap-around-the-workspace|wrap-around-all-monitors] <left|right|up|down>
$ vhspaces focus west
vhspaces: focus: 'west' is not a valid direction; use left, right, up or down
$ vhspaces workspace 10
vhspaces: ?
```
