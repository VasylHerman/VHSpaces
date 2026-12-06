---
title: Troubleshooting
description: Fixes for common problems.
---

## Windows disappeared

A window you cannot see is most likely on another [workspace](../guides/workspaces/). Click its
app in the Dock, or switch to it with `cmd-tab`, and VHSpaces shows that workspace.
`vhspaces debug-state` says which workspace each window is on.

Windows of hidden workspaces wait in the bottom-right corner of the screen, with a single point
showing. VHSpaces brings every window it manages back on screen whenever it stops managing them:

- when you turn it off: **Enabled** in the menu, or `vhspaces disable`
- when you quit it, or it is stopped with `kill` (SIGTERM, SIGINT or SIGHUP)
- when you press the **panic key `ctrl-alt-cmd-escape`**: it restores every window and quits,
  whatever state VHSpaces is in
- when it crashes: a fresh VHSpaces starts in its place, restores the windows and exits

Windows on other displays stay where they are. Only windows whose title bar you cannot reach are
moved, onto the main display.

Only a forced stop (`kill -9`, Activity Monitor's **Force Quit**) gives VHSpaces no chance. Then
start VHSpaces again: it tiles every window it finds on the workspace on screen. Or bring a
window back yourself: click its app in the Dock and
choose **Window → Fill & Arrange → Fill**.

## The Accessibility permission keeps resetting

macOS ties the permission to the certificate the app is signed with. Builds signed with the same
certificate keep it. It resets when the certificate changes, for example after deleting
`~/.local/share/vhspaces-dev/`. Then remove VHSpaces from System Settings → Privacy & Security →
Accessibility with the **−** button, start VHSpaces and turn it on again.

## Windows jump around or flicker

Another window manager, or Stage Manager, is moving the same windows. Quit the other window
manager and turn Stage Manager off.

## `vhspaces` says VHSpaces is not running

The CLI could not reach the app (exit code `69`). Check that VHSpaces is running. If it runs but the
CLI still cannot reach it, check that both use the same socket: an exported `VHSPACES_SOCKET` in
your shell must also be set for the app. Run `vhspaces ping` to test the connection.

## Reporting a bug

Attach the output of `vhspaces debug-state`. It shows the layout VHSpaces wants and where every
window really is. Window titles are included, so remove any you do not want to share.

## Uninstall

1. Quit VHSpaces from the menu bar.
2. Delete `VHSpaces.app`.
3. Delete the config folder `~/.config/vhspaces`.
4. Remove VHSpaces from System Settings → Privacy & Security → Accessibility.
