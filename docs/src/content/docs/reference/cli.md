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

| Command | What it does |
| --- | --- |
| `vhspaces debug-state` | Prints the window manager's state as JSON: the tree of each workspace, every window and the frame the layout gives it, the focused window, and the settings (Accessibility permission, allowlist, dry run, gaps). |
| `vhspaces list-windows` | Prints every window VHSpaces sees as JSON, with `managed: true` for the windows it tiles. |
| `vhspaces ping` | Checks that VHSpaces is running and prints its version. |
| `vhspaces enable` | Starts managing windows again, like **Enabled** in the menu. |
| `vhspaces disable` | Stops managing windows and brings every window back on screen. VHSpaces keeps running. |
| `vhspaces restore-windows` | Brings every managed window that is off screen back and prints how many. |
| `vhspaces --version` | Prints the version of the CLI itself. |
| `vhspaces --help` | Lists the commands. |

Commands that move focus and windows come with the command set
([#11](https://github.com/VasylHerman/VHSpaces/issues/11)).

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
| `1` | VHSpaces refused the command, for example an unknown command. The reason is printed. |
| `64` | Wrong usage of the CLI itself. |
| `69` | VHSpaces is not running. |
| `74` | Any other communication error. |

## How it connects

The CLI sends one JSON line over a Unix domain socket and prints the answer. The socket is
`vhspaces-<user id>.sock` in your private temporary folder (the one `$TMPDIR` points to); set
`VHSPACES_SOCKET` to use another path for both the app and the CLI.

Only your user account can connect: the socket can only be opened by its owner, and VHSpaces checks
who is connecting. Only one VHSpaces runs at a time; a second one quits when it finds the first
answering on the socket.
