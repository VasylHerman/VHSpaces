---
title: Workspaces
description: Virtual workspaces 1–9.
sidebar:
  order: 2
---

Each workspace has its own [tree](../tiling/) of windows, and each display shows one.
Workspaces 1 to 9 are always there; you can add [named workspaces](#named-workspaces) such as `S`
or `mail`. VHSpaces manages them itself instead of macOS Spaces, so switching has no
animation and takes a fraction of a second.

| Keys | Command | Does |
| --- | --- | --- |
| `alt-1` … `alt-9` | `workspace <name>` | show that workspace |
| `alt-shift-1` … `alt-shift-9` | `move-node-to-workspace <name>` | send the focused window there |
| `alt-tab` | `workspace-back-and-forth` | back to the workspace you came from; again to return |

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

## Named workspaces

A workspace name is up to 16 letters, digits, `-` or `_`: `S`, `mail`, `web-2`. Case does not
matter, as in i3: `s` and `S` are the same workspace, shown as it was first written.

- Using a new name creates the workspace: `vhspaces workspace mail`, a key, or a
  [rule](../configuration/#rules-for-apps).
- A workspace you created this way goes away when it is empty and not on a display.
- The `persistent-workspaces` setting lists the ones that always exist, in order, even when
  empty: `1` to `9` without a config file. Where an order matters (the first empty workspace for a display, the
  menu), it is this list, then the others in the order they were created.

Keys for named workspaces go in the [config file](../configuration/), next to your other keys
(a config file replaces the default keys):

```toml
config-version = 2
persistent-workspaces = ["1", "2", "3", "I", "S", "M"]

[mode.main.binding]
alt-i = 'workspace I'
alt-shift-i = 'move-node-to-workspace I'
alt-s = 'workspace S'
alt-shift-s = 'move-node-to-workspace S'
```

Every `alt-<letter>` and `alt-shift-<letter>` is free for this except `h`, `j`, `k` and `l`.
The menu bar shows names of up to 3 characters whole and cuts longer ones; the menu shows them
whole.

## Several displays

Each display shows its own workspace, and the one with focus is the **current** workspace:
commands and keys act on it. When VHSpaces starts, the main display shows workspace 1 and every
other display the next empty workspace.

A click anywhere on a display, on a window or on its desktop, makes its workspace the current one.
When you move the last window of the current workspace to another display, the window keeps
focus, so that display's workspace becomes the current one, and moving the window back works
right away. Whenever no window of the current workspace has focus, window commands act on the
window that has focus on another display.

The menu bar shows the workspace of every display, left to right as the displays are arranged, the
current one in bold: `1 │ 2` with **2** bold means two displays, and the right one has focus. With
one display it shows just its workspace. Names are in a fixed-width font, so `I`, `l` and `1` are
easy to tell apart and the title keeps its width. The menu lists every workspace with its apps
(`S – Slack`): the ones in `persistent-workspaces` first, then the others by name. Click one to switch to it.

- `workspace <name>` for a workspace on another display moves focus there. A hidden workspace
  comes back on the display it was last shown on, and focus goes there; one never shown before
  (or whose display is gone) opens on the main display.
- Clicking a window on another display makes its workspace the current one.
- `focus` (`alt-h/j/k/l`) crosses to the next display at the edge of this one.
- `move` (`alt-shift-h/j/k/l`) takes the window to the next display when it cannot move further
  on this one, and focus goes with it.
- `move-workspace-to-monitor` (`alt-ctrl-shift-h/j/k/l`, or `alt-shift-tab` for the next display
  left to right, going round) moves the whole current workspace to another display; it stays current. The
  workspace that display showed is hidden, and the display left behind shows the first empty
  workspace.
- `move-node-to-monitor <direction|next|prev>` sends the focused window to the workspace on
  another display; with `--focus-follows-window` focus goes with it.
- `workspace next` and `workspace prev` go to the workspace after or before the current one in the
  menu's list, and `move-node-to-workspace next|prev` sends the window there; `--wrap-around` goes
  round. A workspace can therefore not be named `next` or `prev`.
- `summon-workspace <name>` (`alt-ctrl-1` … `alt-ctrl-9`) brings a workspace to the display with
  focus, also from another display, which then shows the first empty workspace.
- `focus-monitor` (`alt-ctrl-h/j/k/l`) moves focus to another display, also one whose workspace
  has no windows. Typing still goes to the last window until you click or open another.
- **The mouse pointer can follow focus.** With
  `on-focused-monitor-changed = ['move-mouse monitor-lazy-center']` in the
  [config](../configuration/), a key or command that moves focus to another display also moves the
  pointer to the middle of it, so the next click or scroll lands there. A pointer already on that
  display stays where it is, and clicks never move it. Off by default.
- **Pinning a workspace to a display** keeps it there: `workspace` shows it on that display, and
  `move-workspace-to-monitor` and `summon-workspace` leave it in place. Pin by role, number (left
  to right, from 1) or name, the first that is connected wins; while none is, the workspace
  behaves like any other:

  ```toml
  [workspace-to-monitor-force-assignment]
  1 = 'main'
  C = 'secondary'              # the first other display, left to right
  S = 2
  M = ['DELL', 'main']         # a display whose name contains DELL, else the main one
  ```
- **Unplugging a display** hides its workspace: its windows wait like those of any hidden
  workspace, and `workspace <name>` shows them on another display. **Plugging it back in**
  brings the same workspace back to it, unless that workspace is now shown on another display:
  then the display gets the first empty workspace.

## Where hidden windows go

macOS cannot hide a single window of an app, so VHSpaces moves the windows of other workspaces
to a bottom corner of the main display, with a single point left on screen: the bottom-right
one, or the bottom-left one when another display is to the right, so the windows never move to
another display. They keep running as usual.

Whenever VHSpaces stops managing windows, it brings every one of them back on screen: when you
turn it off (**Enabled** in the menu), quit it, press the panic key `ctrl-alt-cmd-esc`, or when
it crashes. See [Troubleshooting](../../troubleshooting/#windows-disappeared) if a window is
still missing.

`vhspaces debug-state` lists every workspace with windows, each display and its workspace under
`displays`, the current workspace under `currentWorkspace`, and each window's `workspace`.
