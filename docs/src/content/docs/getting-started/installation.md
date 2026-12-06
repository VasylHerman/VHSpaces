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
brew install --cask vasylherman/tap/vhspaces
```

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
**Accessibility** permission. On first start VHSpaces asks macOS to show the permission dialog.
Click **Open System Settings** and turn on **VHSpaces** in Privacy & Security → Accessibility.
If it is not listed, click **+** and add `VHSpaces.app` from Applications.

Without the permission VHSpaces does not touch any window.

## Update and uninstall

- Homebrew: `brew upgrade --cask vhspaces`, `brew uninstall --cask vhspaces`
- Manual install: see [Uninstall](../../troubleshooting/#uninstall).
