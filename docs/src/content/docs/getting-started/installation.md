---
title: Installation
description: Install VHSpaces and grant it the Accessibility permission.
sidebar:
  order: 1
---

:::caution[Early preview]
VHSpaces 0.x releases are early previews: the app is still being built and may not do much yet.
Follow progress in the [changelog](https://github.com/VasylHerman/VHSpaces/blob/main/CHANGELOG.md).
:::

You do not need Xcode or any developer tools to install VHSpaces. It requires macOS 15 or later
and runs on Apple Silicon and Intel Macs.

## With Homebrew

```sh
brew trust --cask vasylherman/tap/vhspaces
brew install --cask vasylherman/tap/vhspaces
```

Homebrew only installs casks from other taps than its own after you trust them; the first line
trusts this one cask, not the whole tap.

This installs `VHSpaces.app` into `/Applications` and the `vhspaces` command line tool.

## Download

1. Download `VHSpaces-<version>.zip` from the
   [latest release](https://github.com/VasylHerman/VHSpaces/releases/latest).
2. Unzip it and drag **VHSpaces** into **Applications**.

## First launch: "Apple could not verify VHSpaces"

VHSpaces is not notarized by Apple yet, so macOS blocks the first launch. To allow it:

1. Open VHSpaces once and close the warning.
2. Open System Settings → Privacy & Security, scroll down and click **Open Anyway** next to the
   message about VHSpaces, then confirm.

Or, in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/VHSpaces.app
```

## Before the first launch

- **Quit any other window manager.** Two tiling window managers fight over the same windows.
- **Turn Stage Manager off:** System Settings → Desktop & Dock → Stage Manager.

## Accessibility permission

VHSpaces moves and resizes windows through the macOS Accessibility API, so it needs the
**Accessibility** permission.

1. Start VHSpaces. macOS shows a dialog saying that VHSpaces would like to control this computer.
   Click **Open System Settings**.
2. In Privacy & Security → Accessibility, turn on **VHSpaces**. If it is not listed, click **+**
   and add `VHSpaces.app` from Applications.
3. That is all: VHSpaces notices within a second and starts tiling. No restart needed.

Until the permission is granted, VHSpaces does not touch any window. Its menu bar item shows a
warning triangle, and its menu says what is missing and has **Open Accessibility Settings…**, which
takes you straight to the right place. If you turn the permission off later, VHSpaces stops
managing windows until you turn it on again.

## The menu bar item

VHSpaces has no Dock icon and no window. It lives in the menu bar, where it shows the number of the
current workspace. Its menu has:

- **Enabled**: turn tiling off and on. Turning it off brings every window back on screen and leaves
  the windows alone; VHSpaces keeps running.
- **Restore All Windows**: bring back any window that ended up off screen.
- **Quit VHSpaces**: every window comes back on screen.

The same actions are available from the [command line](../../reference/cli/):
`vhspaces enable`, `vhspaces disable`, `vhspaces restore-windows`.

## Update and uninstall

- Homebrew: `brew upgrade --cask vhspaces`, `brew uninstall --cask vhspaces`
- Manual install: see [Uninstall](../../troubleshooting/#uninstall).
