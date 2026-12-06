---
title: Troubleshooting
description: Fixes for common problems.
---

## Windows disappeared

Windows of hidden workspaces are parked just off the edge of the screen. Quitting VHSpaces from
the menu bar brings every window back.

If VHSpaces crashed or was force-quit, start it again and quit it from the menu bar. If a window
is still missing, click its app in the Dock and choose **Window → Fill & Arrange → Fill** to bring
it back to the visible screen.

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
