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

This installs `VHSpaces.app` into `/Applications` and the `vhspaces` command line tool. VHSpaces
is not notarized by Apple yet; Homebrew clears the download mark after installing, so macOS opens
it without a warning.

## Download

1. Download `VHSpaces-<version>.zip` from the
   [latest release](https://github.com/VasylHerman/VHSpaces/releases/latest).
2. Unzip it and drag **VHSpaces** into **Applications**.

## First launch: "Apple could not verify VHSpaces"

VHSpaces is not notarized by Apple yet, so macOS blocks the first launch of a downloaded copy
(Homebrew installs are not affected). To allow it:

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
- **Group windows by application in Mission Control** (recommended): VHSpaces parks the windows of
  hidden workspaces at the edge of the screen, and grouping keeps Mission Control tidy. System
  Settings → Desktop & Dock → Mission Control → **Group windows by application**, or:

  ```sh
  defaults write com.apple.dock expose-group-apps -bool true && killall Dock
  ```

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
current workspace (with several displays, the workspace of each, the current one marked with `*`). Its menu has:

- **Workspaces**: every workspace with the apps on it, such as `S – Slack`. The current one has a
  check mark, one that another display shows is bold, and an empty one on a display names the
  display. Click a workspace to switch to it.
- **Enabled**: turn tiling off and on. Turning it off brings every window back on screen and leaves
  the windows alone; VHSpaces keeps running.
- **Restore All Windows**: bring back any window that ended up off screen.
- **Launch at Login**: start VHSpaces when you log in. It appears in System Settings → General →
  Login Items & Extensions. If you turn it off there, the menu says **Launch at Login: Allow in
  System Settings…** and opens that page.
- **Reload Config**: read the [config file](../../guides/configuration/) again.
- **Quit VHSpaces**: every window comes back on screen.

The same actions are available from the [command line](../../reference/cli/):
`vhspaces enable`, `vhspaces disable`, `vhspaces restore-windows`.

## Update

Your settings and the Accessibility permission stay: every release is signed with the same
certificate.

**With Homebrew:**

```sh
brew upgrade --cask vhspaces
```

It quits VHSpaces first, which brings every window back on screen. Then start VHSpaces again
from Applications.

**Downloaded:**

1. Quit VHSpaces from the menu bar. Every window comes back on screen.
2. Download the new `VHSpaces-<version>.zip` from the
   [latest release](https://github.com/VasylHerman/VHSpaces/releases/latest), unzip it and drag
   **VHSpaces** into **Applications**, replacing the old one.
3. Start VHSpaces. If macOS says it cannot verify the app, allow it as on the
   [first launch](#first-launch-apple-could-not-verify-vhspaces).

The menu shows the version you run, and `vhspaces ping` prints it.

## Uninstall

**With Homebrew:**

```sh
brew uninstall --cask vhspaces          # the app and the vhspaces command
brew uninstall --cask --zap vhspaces    # also the config folder ~/.config/vhspaces
```

**Downloaded:**

1. Quit VHSpaces from the menu bar. Every window comes back on screen.
2. Move **VHSpaces** from Applications to the Bin.
3. If you made a config file, delete the folder `~/.config/vhspaces`.

Either way, macOS keeps VHSpaces in the Accessibility list: remove it in System Settings →
Privacy & Security → Accessibility with the **−** button.
