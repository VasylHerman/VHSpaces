---
title: Permissions and privacy
description: What VHSpaces can access, what it does with it, and how to check.
---

A window manager needs a powerful permission, so here is exactly what VHSpaces uses it for.

## What it uses

- **Accessibility**, and nothing else. VHSpaces uses it to see which windows are open (app, title,
  position, size, whether minimized or fullscreen), to move and resize them, and to bring a
  window to the front. Without it VHSpaces does not touch any window.
- **Global keys** (`ctrl-alt-cmd-esc` always, the [keybindings](../reference/keybindings/)
  while it manages windows) through the system hotkey API. This needs no permission and sees only the keys VHSpaces registered, never other
  typing.

## What it never does

- It does not record or capture the screen, and does not ask for Screen Recording.
- It does not read what is inside windows: no text, no documents, no passwords.
- It does not log keystrokes or synthesize key presses or clicks.
- It does not connect to the network. No analytics, no update checks, no telemetry.
- It does not start programs or move the mouse pointer on its own. It does only when your
  [config](../guides/configuration/#running-programs) asks for it: `exec-and-forget`,
  `after-startup-command`, `exec-on-workspace-change`, `move-mouse`.

Its logs name windows by number, not by title. Titles appear only in the output of
`vhspaces debug-state` and `vhspaces list-windows`, which only your user account can request (see
[How it connects](../reference/cli/#how-it-connects)).

## How to check

VHSpaces is open source under [VasylHerman/VHSpaces](https://github.com/VasylHerman/VHSpaces).

- **No test hooks in the app.** Testing drives a separate test Mac from outside, with tools built
  into macOS. The release build fails if the app contains any test hook
  (`scripts/check-no-test-hooks.sh`).
- **Permissions:** System Settings → Privacy & Security lists VHSpaces under Accessibility only.
- **Network:** a firewall such as Little Snitch or LuLu never sees a connection from VHSpaces.

Releases are built from the tagged source. Releases are not notarized by Apple yet (see
[Installation](../getting-started/installation/)).
