---
title: Tiling and splits
description: How VHSpaces arranges windows, and how to move focus and windows.
sidebar:
  order: 1
---

VHSpaces arranges windows so they fill the screen without overlapping. You do not drag or resize
them; you tell VHSpaces where they go.

## The tree

A workspace is a tree. **Containers** split their space **side by side** (`h`) or **stacked**
(`v`), and **windows** are the leaves. `vhspaces debug-state` shows it in a compact form:

```text
h[1 v[2 3]]      1 on the left; 2 above 3 on the right
┌──────┬──────┐
│      │  2   │
│  1   ├──────┤
│      │  3   │
└──────┴──────┘
```

- A **new window** goes next to the focused window, in the same container, and the windows in
  that container share its space equally.
- A **closed or minimized window** gives its space back. Fullscreen windows, dialogs and sheets
  are left alone.
- A window you **drag away** snaps back into place once you let go.
- There are 8-point gaps between the windows and around the edge of the screen.

## Moving focus

`vhspaces focus left` (or `right`, `up`, `down`) focuses the nearest window in that direction: the
one beside the focused window, and if several are, the one best lined up with it. At the edge of
the screen nothing happens; focus does not wrap around.

## Moving windows

`vhspaces move left` (or `right`, `up`, `down`) moves the focused window:

| Before | Command | After |
| --- | --- | --- |
| `h[1 2 3]`, focus on 2 | `move right` | `h[1 3 2]`: swapped with its neighbour |
| `h[1 v[2 3]]`, focus on 1 | `move right` | `v[2 3 1]`: into the container next to it |
| `h[1 v[2 3]]`, focus on 2 | `move left` | `h[1 2 3]`: out of its container |
| `h[1 v[2 3]]`, focus on 2 | `move up` | `v[2 h[1 3]]`: a new row across the whole screen |

At the edge of the screen nothing happens.

## Changing a split

`vhspaces layout v` stacks the focused window and its siblings, `layout h` puts them side by
side, and `layout toggle` switches between the two.

## Keys

Keybindings for all of this (`alt-h/j/k/l` to focus, `alt-shift-h/j/k/l` to move, `alt-slash` to
toggle the split) are planned ([#13](https://github.com/VasylHerman/VHSpaces/issues/13)). Until
then, bind the `vhspaces` commands to keys with any shortcut tool. Every command is in the
[Commands reference](../../reference/commands/).
