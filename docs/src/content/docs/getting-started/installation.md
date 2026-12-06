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
mise run check    # build and run the tests
```

## Before the first launch

- **Quit any other window manager.** Two tiling window managers fight over the same windows.
- **Turn Stage Manager off:** System Settings → Desktop & Dock → Stage Manager.

## Accessibility permission

VHSpaces moves and resizes windows through the macOS Accessibility API, so it needs the
**Accessibility** permission: System Settings → Privacy & Security → Accessibility.
Turn on **VHSpaces** in the list.

Without the permission VHSpaces does not touch any window and says so in its menu bar menu.
