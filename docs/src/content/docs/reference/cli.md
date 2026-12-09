---
title: vhspaces CLI
description: The vhspaces command line client.
---

`vhspaces` talks to the running VHSpaces app. Use it in scripts, to check what VHSpaces is doing,
and when reporting a bug.

## Install

- **Homebrew:** `brew trust --cask vasylherman/tap/vhspaces` and
  `brew install --cask vasylherman/tap/vhspaces` put `vhspaces` on your `PATH`.
- **Manual install or a build from source:** the CLI is inside the app. Link it into a folder on
  your `PATH`:

  ```sh
  ln -s /Applications/VHSpaces.app/Contents/Resources/bin/vhspaces /usr/local/bin/vhspaces
  ```

## Usage

```sh
vhspaces <command> [args]
```

JSON answers are indented with sorted keys, ready for [`jq`](https://jqlang.org).

The full list, with what each command does, is in
[Commands](../commands/). The most useful from Terminal:

| Command | What it does |
| --- | --- |
| `vhspaces debug-state` | The window manager's state as JSON: tree, windows and their frames, focus, settings. |
| `vhspaces list-windows` | Every window VHSpaces sees, with `managed: true` for the windows it tiles. |
| `vhspaces layout toggle` | Switch the focused window and its siblings between side by side and stacked. |
| `vhspaces disable` / `enable` | Stop and start managing windows. |
| `vhspaces --version` | The version of the CLI itself. |
| `vhspaces --help` | Every command, with a short description. |

A command with a typo or a wrong argument is refused with a hint, even when VHSpaces is not
running.

### Examples

```sh
# The layout of the first workspace in compact form, e.g. h[249 v[247 248]]
vhspaces debug-state | jq -r '.workspaces[0].notation'

# Titles of the windows VHSpaces tiles
vhspaces list-windows | jq -r '.[] | select(.managed) | .title'

# Windows that are not where the layout wants them
vhspaces list-windows | jq '.[] | select(.managed and .frame != .target) | .id'
```

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Done. |
| `1` | VHSpaces refused the command, for example `layout` with no window focused, or a config file with a mistake. The reason is printed. |
| `64` | Wrong usage: an unknown command, wrong arguments or an unknown option. |
| `69` | VHSpaces is not running, or quit while `subscribe` ran. |
| `74` | Any other communication error. |

## How it connects

The CLI sends one JSON line over a Unix domain socket and prints the answer. The socket is
`vhspaces-<user id>.sock` in your private temporary folder (the one `$TMPDIR` points to); set
`VHSPACES_SOCKET` to use another path for both the app and the CLI.

Only your user account can connect: the socket can only be opened by its owner, and VHSpaces checks
who is connecting. Only one VHSpaces runs at a time; a second one quits when it finds the first
answering on the socket.
