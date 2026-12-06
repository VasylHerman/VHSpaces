---
title: Installation
description: Build VHSpaces from source and grant it the Accessibility permission.
---

:::caution[No release yet]
VHSpaces has no downloadable release yet. For now it is built from source.
:::

## Requirements

- macOS 15 or later
- Command Line Tools (`xcode-select --install`) or Xcode, with Swift 6.2 or later
- [mise](https://mise.jdx.dev) to run the project tasks

## Build from source

```sh
git clone https://github.com/VasylHerman/VHSpaces.git
cd VHSpaces
mise run check       # build and run the tests
mise run dev:cert    # once: create the local "VHSpaces Dev" signing certificate
mise run run         # build, sign, install to ~/Applications and start
```

`mise run dev:cert` creates a self-signed certificate in its own keychain at
`~/.local/share/vhspaces-dev/`. It does not touch your login keychain. Every build is signed with
it, so macOS keeps the Accessibility permission when you install a newer build.

## Before the first launch

- **Quit any other window manager.** Two tiling window managers fight over the same windows.
- **Turn Stage Manager off:** System Settings → Desktop & Dock → Stage Manager.

## Accessibility permission

VHSpaces moves and resizes windows through the macOS Accessibility API, so it needs the
**Accessibility** permission: System Settings → Privacy & Security → Accessibility.
On first start VHSpaces asks macOS to show the permission dialog. Click **Open System Settings**
and turn on **VHSpaces**. If it is not listed, click **+** and add `~/Applications/VHSpaces.app`.

Without the permission VHSpaces does not touch any window and says so in its menu bar menu.
