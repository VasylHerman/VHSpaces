---
title: Workspaces
description: Virtual workspaces 1–9.
sidebar:
  order: 2
---

VHSpaces has nine workspaces, numbered 1 to 9, each with its own [tree](../tiling/) of windows.
Each display shows one. VHSpaces manages them itself instead of macOS Spaces, so switching has no
animation and takes a fraction of a second.

| Keys | Command | Does |
| --- | --- | --- |
| `alt-1` … `alt-9` | `workspace <1-9>` | show that workspace |
| `alt-shift-1` … `alt-shift-9` | `move-node-to-workspace <1-9>` | send the focused window there |

- **Switching** lays out the windows of the new workspace and focuses the window that had focus
  there last. Switching to the current workspace does nothing.
- **Sending a window** away hides it and focuses its neighbour. It appears next to the window
  that had focus on its new workspace.
- **New windows** open on the workspace of the display they appear on, unless a [rule](../configuration/#rules-for-apps)
  sends an app's windows to another one.
- **Floating windows** belong to a workspace too, and come back where you left them.
- **Dialogs and panels** go with their app's windows: on the workspace on screen if the app has
  a window there, else on the workspace of its window. They hide and come back with it. Panels
  of an app with no windows on any workspace stay where they are.
- **Clicking a hidden window's app** in the Dock or switching to it with `cmd-tab` shows the
  workspace that window is on.
- A workspace with no windows is empty. After switching to one, the app you came from stays
  active, so typing still goes to its (hidden) window until you click or open another.

## Several displays

Each display shows its own workspace, and the one with focus is the **current** workspace:
commands and keys act on it. When VHSpaces starts, the main display shows workspace 1 and every
other display the next empty workspace.

The menu bar shows the workspace of every display, left to right as the displays are arranged,
the current one in bold: `1 2` with **2** bold means two displays, and the right one has focus.
With one display it shows just its number. The menu names each display and its workspace.

- `workspace <1-9>` for a workspace on another display moves focus there. A hidden workspace
  takes the place of the current one on its display.
- Clicking a window on another display makes its workspace the current one.
- `focus` (`alt-h/j/k/l`) crosses to the next display at the edge of this one.
- `move` (`alt-shift-h/j/k/l`) takes the window to the next display when it cannot move further
  on this one, and focus goes with it.
- `move-workspace-to-display` (`alt-ctrl-shift-h/j/k/l`, or `alt-shift-tab` for the next display
  left to right) moves the whole current workspace to another display; it stays current. The
  workspace that display showed is hidden, and the display left behind shows the first empty
  workspace.
- `summon-workspace <1-9>` (`alt-ctrl-1` … `alt-ctrl-9`) brings a workspace to the display with
  focus, also from another display, which then shows the first empty workspace.
- `focus-display` (`alt-ctrl-h/j/k/l`) moves focus to another display, also one whose workspace
  has no windows. Typing still goes to the last window until you click or open another.
- **Unplugging a display** hides its workspace: its windows wait like those of any hidden
  workspace, and `workspace <1-9>` shows them on another display. **Plugging it back in**
  brings the same workspace back to it, unless that workspace is now shown on another display:
  then the display gets the first empty workspace.

## Where hidden windows go

macOS cannot hide a single window of an app, so VHSpaces moves the windows of other workspaces
to a bottom corner of the main display, with a single point left on screen: the bottom-right
one, or the bottom-left one when another display is to the right, so the windows never move to
another display. They keep running as usual.

Whenever VHSpaces stops managing windows, it brings every one of them back on screen: when you
turn it off (**Enabled** in the menu), quit it, press the panic key `ctrl-alt-cmd-escape`, or when
it crashes. See [Troubleshooting](../../troubleshooting/#windows-disappeared) if a window is
still missing.

`vhspaces debug-state` lists every workspace with windows, each display and its workspace under
`displays`, the current workspace under `currentWorkspace`, and each window's `workspace`.
