---
title: Build from source
description: Build, sign and run VHSpaces yourself. For developers and testers.
sidebar:
  order: 3
---

This page is for developers and testers. To use VHSpaces, [install a release](../installation/)
instead: no developer tools needed.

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

The app is installed to `~/Applications/VHSpaces.app`. Grant it the Accessibility permission as
described in [Installation](../installation/#accessibility-permission).

## Release build

`mise run release:build` builds the universal (Apple Silicon + Intel) release zip into `dist/`
from a clean export of a commit, the same way published releases are built.
