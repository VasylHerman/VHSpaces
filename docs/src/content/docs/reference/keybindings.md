---
title: Keybindings
description: The keys VHSpaces listens to and the commands they run.
---

<!-- Generated from Sources/VHSpacesCore/Commands/Keybinding.swift by `mise run docs:generate`. Do not edit by hand. -->

These are the default keys. VHSpaces listens to them in every app while it manages windows. When you turn it off (**Enabled** in the menu, or `vhspaces disable`), the keys type as usual again. Each key runs a [command](../commands/), the same as `vhspaces <command>`.

`alt` is the Option (⌥) key. Letters mean the key at that place on a US keyboard, whatever input source is selected: `alt-h` is the same key in the Ukrainian layout.

| Keys | Command | What it does |
| --- | --- | --- |
| `alt-h` `alt-j` `alt-k` `alt-l` | `focus [--boundaries workspace\|all-monitors-outer-frame] [--boundaries-action stop\|fail\|wrap-around-the-workspace\|wrap-around-all-monitors] <left\|right\|up\|down>` | Focus the nearest window in that direction, on the next display at the edge of this one (the display itself when its workspace is empty). Past the last display it does nothing. `--boundaries workspace` keeps focus on the current workspace; `--boundaries-action` says what happens with no window that way: `stop` (the default), `fail`, or wrap around to the far side of the workspace or of all displays. |
| `alt-shift-h` `alt-shift-j` `alt-shift-k` `alt-shift-l` | `move <left\|right\|up\|down>` | Move the focused window in that direction: swap it with the window next to it, move it into the container next to it, or move it out of its own container. At the edge of a display it goes to the next display, and focus goes with it. |
| `alt-1` … `alt-9` | `workspace [--wrap-around] <name>` | Switch to that workspace: focus its display if it is shown, or show it on the focused display. A name such as `1` or `S`; a new name creates the workspace. `next` and `prev` go to the workspace after or before this one in the menu's list (`--wrap-around` goes round). |
| `alt-shift-1` … `alt-shift-9` | `move-node-to-workspace [--focus-follows-window] [--wrap-around] <name>` | Send the focused window to that workspace, or to the `next` or `prev` one in the menu's list (`--wrap-around` goes round). With `--focus-follows-window` focus goes with it. |
| `ctrl-alt-shift-h` … `alt-shift-tab` | `move-workspace-to-monitor [--wrap-around] <left\|right\|up\|down\|next\|prev>` | Move the current workspace to the display in that direction, or the next or previous one left to right (`next`, `prev`), and keep it current. With `--wrap-around`, `next` on the last display goes to the first (and `prev` the other way). The workspace that display showed is hidden; the display left behind shows the first empty workspace. |
| `alt-tab` | `workspace-back-and-forth` | Switch to the workspace that was current before this one; again to come back. On another display, focus goes there. |
| `ctrl-alt-1` … `ctrl-alt-9` | `summon-workspace <name>` | Bring that workspace to the display with focus and switch to it. If another display shows it, that display gets the first empty workspace. With one display, the same as `workspace`. |
| `ctrl-alt-h` `ctrl-alt-j` `ctrl-alt-k` `ctrl-alt-l` | `focus-monitor [--wrap-around] <left\|right\|up\|down\|next\|prev>` | Focus the display in that direction, or the next or previous one left to right (`next`, `prev`; `--wrap-around` goes round): its workspace becomes the current one, also when it has no windows. |
| `alt-slash` | `layout tiles horizontal vertical` | Arrange the focused window and its siblings side by side (`h`, `horizontal`), stacked (`v`, `vertical`), or switch between the two (`toggle`). `accordion` puts them on top of each other, each shifted a little so the edges of the others show; `tiles` lays them out again. An accordion stays one when its direction changes. `floating` takes the window out of the tiling, `tiling` puts it back. With several values, the windows take the first one they do not have yet: `layout tiles horizontal vertical` goes from an accordion to tiles, then switches between side by side and stacked. |
| `alt-comma` | `layout accordion horizontal vertical` | Arrange the focused window and its siblings side by side (`h`, `horizontal`), stacked (`v`, `vertical`), or switch between the two (`toggle`). `accordion` puts them on top of each other, each shifted a little so the edges of the others show; `tiles` lays them out again. An accordion stays one when its direction changes. `floating` takes the window out of the tiling, `tiling` puts it back. With several values, the windows take the first one they do not have yet: `layout tiles horizontal vertical` goes from an accordion to tiles, then switches between side by side and stacked. |
| `alt-minus` | `resize smart -50` | Make the focused window wider or taller (`+N`), or narrower or shorter (`-N`), by N points. `smart` resizes along its container's direction (width among windows side by side, height among stacked ones), `smart-opposite` across it. The space comes from the windows next to it. When the window fills that dimension, its container is resized instead. |
| `alt-equal` | `resize smart +50` | Make the focused window wider or taller (`+N`), or narrower or shorter (`-N`), by N points. `smart` resizes along its container's direction (width among windows side by side, height among stacked ones), `smart-opposite` across it. The space comes from the windows next to it. When the window fills that dimension, its container is resized instead. |
| `alt-shift-minus` | `resize smart-opposite -50` | Make the focused window wider or taller (`+N`), or narrower or shorter (`-N`), by N points. `smart` resizes along its container's direction (width among windows side by side, height among stacked ones), `smart-opposite` across it. The space comes from the windows next to it. When the window fills that dimension, its container is resized instead. |
| `alt-shift-equal` | `resize smart-opposite +50` | Make the focused window wider or taller (`+N`), or narrower or shorter (`-N`), by N points. `smart` resizes along its container's direction (width among windows side by side, height among stacked ones), `smart-opposite` across it. The space comes from the windows next to it. When the window fills that dimension, its container is resized instead. |
| `ctrl-alt-b` | `balance` | Give the windows of the current workspace equal sizes again. |
| `alt-shift-space` | `toggle-floating` | Take the focused window out of the tiling, or put it back. |
| `ctrl-alt-r` | `reload-config` | Read the config file again. |
| `ctrl-alt-cmd-esc` | | **Panic:** bring every window back on screen and quit VHSpaces. Works in every state and cannot be changed. |

## When a key does not work

Another app may have taken the same keys first. VHSpaces then lists them in its menu (**Keys taken by other apps**) and in `vhspaces debug-state` under `keybindings.failed`; the other keys still work. Quit the other app or change its shortcut, then turn VHSpaces off and on again.

## Changing the keys

These are the keys without a config file. With one, its `[mode.main.binding]` table lists every key instead: see the [Configuration guide](../../guides/configuration/#keys).
