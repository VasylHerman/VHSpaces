---
title: Workspaces
description: Virtual workspaces 1–9.
sidebar:
  order: 2
---

VHSpaces has nine workspaces, numbered 1 to 9, each with its own [tree](../tiling/) of windows.
One is on screen at a time; its number is in the menu bar. VHSpaces manages them itself instead
of macOS Spaces, so switching has no animation and takes a fraction of a second.

| Keys | Command | Does |
| --- | --- | --- |
| `alt-1` … `alt-9` | `workspace <1-9>` | show that workspace |
| `alt-shift-1` … `alt-shift-9` | `move-node-to-workspace <1-9>` | send the focused window there |

- **Switching** lays out the windows of the new workspace and focuses the window that had focus
  there last. Switching to the workspace on screen does nothing.
- **Sending a window** away hides it and focuses its neighbour. It appears next to the window
  that had focus on its new workspace.
- **New windows** open on the workspace on screen, unless a [rule](../configuration/#rules-for-apps)
  sends an app's windows to another one.
- **Floating windows** belong to a workspace too, and come back where you left them.
- **Dialogs and panels** go with their app's windows: on the workspace on screen if the app has
  a window there, else on the workspace of its window. They hide and come back with it. Panels
  of an app with no windows on any workspace stay where they are.
- **Clicking a hidden window's app** in the Dock or switching to it with `cmd-tab` shows the
  workspace that window is on.
- A workspace with no windows is empty. After switching to one, the app you came from stays
  active, so typing still goes to its (hidden) window until you click or open another.
- Workspaces use the main display.

## Where hidden windows go

macOS cannot hide a single window of an app, so VHSpaces moves the windows of other workspaces
to a bottom corner of the main display, with a single point left on screen: the bottom-right
one, or the bottom-left one when another display is to the right, so the windows never move to
another display. They keep running as usual.

Whenever VHSpaces stops managing windows, it brings every one of them back on screen: when you
turn it off (**Enabled** in the menu), quit it, press the panic key `ctrl-alt-cmd-escape`, or when
it crashes. See [Troubleshooting](../../troubleshooting/#windows-disappeared) if a window is
still missing.

`vhspaces debug-state` lists every workspace with windows, the one on screen under
`currentWorkspace`, and each window's `workspace`.
