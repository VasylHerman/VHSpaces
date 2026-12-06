---
title: Keybindings
description: The keys VHSpaces listens to and the commands they run.
---

<!-- Generated from Sources/VHSpacesCore/Commands/Keybinding.swift by `mise run docs:generate`. Do not edit by hand. -->

VHSpaces listens to these keys in every app while it manages windows. When you turn it off (**Enabled** in the menu, or `vhspaces disable`), the keys type as usual again. Each key runs a [command](../commands/), the same as `vhspaces <command>`.

`alt` is the Option (⌥) key. Letters mean the key at that place on a US keyboard, whatever input source is selected: `alt-h` is the same key in the Ukrainian layout.

| Keys | Command | What it does |
| --- | --- | --- |
| `alt-h` `alt-j` `alt-k` `alt-l` | `focus <left\|right\|up\|down>` | Focus the nearest window in that direction. At the edge of the screen it does nothing. |
| `alt-shift-h` `alt-shift-j` `alt-shift-k` `alt-shift-l` | `move <left\|right\|up\|down>` | Move the focused window in that direction: swap it with the window next to it, move it into the container next to it, or move it out of its own container. |
| `alt-1` … `alt-9` | `workspace <1-9>` | Switch to that workspace. *Planned ([#14](https://github.com/VasylHerman/VHSpaces/issues/14)).* |
| `alt-shift-1` … `alt-shift-9` | `move-node-to-workspace <1-9>` | Send the focused window to that workspace. *Planned ([#14](https://github.com/VasylHerman/VHSpaces/issues/14)).* |
| `alt-slash` | `layout toggle` | Arrange the focused window and its siblings side by side (`h`), stacked (`v`), or switch between the two (`toggle`). |
| `alt-shift-space` | `toggle-floating` | Take the focused window out of the tiling, or put it back. *Planned ([#39](https://github.com/VasylHerman/VHSpaces/issues/39)).* |
| `alt-shift-r` | `reload-config` | Read the config file again. *Planned ([#15](https://github.com/VasylHerman/VHSpaces/issues/15)).* |
| `ctrl-alt-cmd-escape` | | **Panic:** bring every window back on screen and quit VHSpaces. Works in every state and cannot be changed. |

## When a key does not work

Another app may have taken the same keys first. VHSpaces then lists them in its menu (**Keys taken by other apps**) and in `vhspaces debug-state` under `keybindings.failed`; the other keys still work. Quit the other app or change its shortcut, then turn VHSpaces off and on again.

Changing the keys in the config file is planned ([#15](https://github.com/VasylHerman/VHSpaces/issues/15)).
