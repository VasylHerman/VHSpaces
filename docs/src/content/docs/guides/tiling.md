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

- A **new window** goes next to the focused window, in the same container, and gets an equal
  share of its space; the windows already there keep their proportions.
- A **closed or minimized window** gives its space back. A minimized window comes back to its
  workspace and its place in it, even when you restore it from another workspace, and that
  workspace is shown. Fullscreen windows, dialogs and sheets are left alone, and so are panels
  without close, minimize and zoom buttons, such as an Open panel.
- The windows of an app **hidden with cmd-h** give their space back too. When you show the app
  again, they return to their workspace and their place in it, and switching to the app shows
  that workspace. With `automatically-unhide-macos-hidden-apps = true` in the
  [config](../configuration/) VHSpaces shows such an app again at once instead.
- A window you **drag away** snaps back into place once you let go.
- There are 8-point gaps between the windows and around the edge of the screen.

## Moving focus

`vhspaces focus left` (or `right`, `up`, `down`) focuses the nearest window in that direction: the
one beside the focused window, and if several are, the one best lined up with it. At the edge of
a display focus goes on to the next display; past the last one nothing happens.

Two options change that, for example `focus --boundaries workspace --boundaries-action
wrap-around-the-workspace left`:

- `--boundaries workspace` looks only at the windows of the current workspace;
  `all-monitors-outer-frame` (the default) at the windows of every display.
- `--boundaries-action` says what happens when no window is that way: `stop` does nothing (the
  default), `fail` reports an error, `wrap-around-the-workspace` comes back in from the far side
  of the workspace, and `wrap-around-all-monitors` from the far side of all displays.

## Moving windows

`vhspaces move left` (or `right`, `up`, `down`) moves the focused window:

| Before | Command | After |
| --- | --- | --- |
| `h[1 2 3]`, focus on 2 | `move right` | `h[1 3 2]`: swapped with its neighbour |
| `h[1 v[2 3]]`, focus on 1 | `move right` | `v[2 3 1]`: into the container next to it |
| `h[1 v[2 3]]`, focus on 2 | `move left` | `h[1 2 3]`: out of its container |
| `h[1 v[2 3]]`, focus on 2 | `move up` | `v[2 h[1 3]]`: a new row across the whole screen |

At the edge of the screen nothing happens.

`swap <direction>` exchanges the focused window with its neighbour that way: each takes the
other's place and size, also across containers. `close` closes the focused window (with
`--quit-if-last-window`, the app quits after its last one), and `focus-back-and-forth` returns to
the window that had focus before.

## Changing a split

`vhspaces layout v` stacks the focused window and its siblings, `layout h` puts them side by
side, and `layout toggle` switches between the two (`horizontal` and `vertical` work too).

With several values, the windows take the first one they do not have yet. The default keys use
this:

- `alt-slash` is `layout tiles horizontal vertical`: an accordion goes back to tiles; tiles switch
  between side by side and stacked.
- `alt-comma` is `layout accordion horizontal vertical`: tiles become an accordion; an accordion
  switches its direction.

## Accordion

`vhspaces layout accordion` puts the focused window and its siblings on top of each other, each
shifted 30 points (`accordion-padding` in the [config](../configuration/)) along the container's direction, so the edges of the others show: a stack of
cards in the space the container had. `focus` steps through them in order (`left`/`right` in a
side-by-side accordion, `up`/`down` in a stacked one) and brings each to the front.
`layout tiles` lays them out again; `layout h`, `layout v` and `layout toggle` change the
accordion's direction and keep it an accordion. `debug-state` shows an accordion with `"accordion": true`,
and its notation with an `a` in front: `ah[1 2 3]`.

A workspace starts with tiles, side by side on a display wider than tall and stacked on a taller
one. To start every workspace as an accordion, or always in one direction, set
`default-root-container-layout = 'accordion'` and `default-root-container-orientation` in the
[config](../configuration/).

## Resizing

`vhspaces resize width +50` makes the focused window 50 points wider; `-50` makes it narrower,
and `resize height` does the same up and down. `resize smart` picks the direction of the window's
container: width among windows side by side, height among stacked ones; `resize smart-opposite`
the other one. The space comes from the windows next to it, in
proportion to their sizes, and no window gets smaller than 5% of its container.

When the window already fills that dimension, its container is resized instead: in
`v[h[1 2] 3]`, `resize height +50` on 1 makes the whole row of 1 and 2 taller. `vhspaces balance`
gives every window of the workspace an equal share again. `debug-state` shows a node's `weight`
when it is not 1.

Some apps cannot get smaller than a certain size (a browser, for example, stays about 500 points
wide). When an app keeps its window bigger than its place, VHSpaces remembers that size and lays
the windows out again: that window keeps its minimum and the others next to it share the rest, so
nothing overlaps. Only when the minimums do not fit on the display do the windows overlap.

Other apps size their windows in steps, such as Terminal, whose windows are a whole number of
character cells. Such a window gets the largest size in its steps that fits its place, so it can
leave a few points free but never overlaps its neighbour.

## Floating windows

`vhspaces toggle-floating` (`alt-shift-space`) takes the focused window out of the layout. It
keeps its place and size, and VHSpaces never moves it: drag and resize it as you like. The other
windows close the gap. Run it again to put the window back, next to the last focused tiled
window.

- A floating window stays on its [workspace](../workspaces/): it is hidden and shown with it, and
  comes back where you left it. `move-node-to-workspace` takes it along, still floating.
- `focus` from a floating window, in any direction, goes back to the last focused tiled window.
  `move` and `layout` work only on tiled windows.
- Dialogs, sheets, panels and palettes are never tiled, so they float already. They go with
  their app's [workspace](../workspaces/).
- `vhspaces debug-state` and `list-windows` show `floating: true`.

## Fullscreen

`vhspaces fullscreen` makes the focused tiled window fill its display, inside the outer gaps; run
it again, or `fullscreen off`, to put it back. With `--no-outer-gaps` it covers the whole display.
The other windows keep their places behind it, and only one window per workspace is fullscreen:
making another one fullscreen puts the first back. `fullscreen on` and `fullscreen off` set it
rather than toggle, which suits a key in the config.

`vhspaces macos-native-fullscreen` is the green button instead: the window moves to its own
macOS Space and leaves the layout until it comes back (`on` and `off` work here too). It still
belongs to its workspace: switching to that workspace shows its Space, switching away goes back
to the desktop. A window already in fullscreen when VHSpaces starts joins the workspace its
[rule](../configuration/#rules-for-apps) names, or else the current one.

## Keys

While VHSpaces manages windows, these keys work in every app (`alt` is the Option key):

| Keys | Does |
| --- | --- |
| `alt-h` `alt-j` `alt-k` `alt-l` | focus left, down, up, right |
| `alt-shift-h` `alt-shift-j` `alt-shift-k` `alt-shift-l` | move the focused window left, down, up, right |
| `alt-slash` | tiles: side by side ↔ stacked; from an accordion, back to tiles |
| `alt-comma` | accordion; in an accordion, switch its direction |
| `alt-minus` `alt-equal` | smaller, bigger by 50 points along the container (`resize smart`) |
| `alt-shift-minus` `alt-shift-equal` | the same across it (`resize smart-opposite`) |
| `ctrl-alt-b` | `balance` |
| `alt-shift-space` | `toggle-floating` |

They are the keys at those places on a US keyboard, so they work in any input source. While
VHSpaces is turned off, they type as usual. Every key is in the
[Keybindings reference](../../reference/keybindings/), and every command in the
[Commands reference](../../reference/commands/).
