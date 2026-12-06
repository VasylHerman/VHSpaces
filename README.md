# VHSpaces

An i3-style tiling window manager for macOS.

📖 **Documentation: https://vasylherman.github.io/VHSpaces/**

- Windows tile automatically in horizontal and vertical splits; nothing overlaps
- Keyboard first: move focus and windows with `alt-h/j/k/l`
- Virtual workspaces 1–9 that switch instantly, without the macOS Spaces animation
- Plain-text TOML config and a `vhspaces` command line client
- Uses only the public Accessibility API and Carbon hotkeys: no SIP changes

> **Status: early work in progress.** Nothing usable yet. The plan lives in the
> [issues](https://github.com/VasylHerman/VHSpaces/issues) and
> [milestones](https://github.com/VasylHerman/VHSpaces/milestones).

## Requirements

- macOS 15 or later
- Command Line Tools (`xcode-select --install`) or Xcode, Swift 6.2+
- [mise](https://mise.jdx.dev) to run the project tasks

## Build

```sh
mise tasks          # list all tasks
mise run build      # build
mise run test       # unit tests
mise run check      # build + format lint + tests: the gate for every change
mise run format     # format the sources
mise run docs:dev   # preview the docs site at http://localhost:4321/VHSpaces/
```

## Using it

VHSpaces needs the **Accessibility** permission to move windows:
System Settings → Privacy & Security → Accessibility.

Turn **Stage Manager off**, and quit any other window manager first: two tiling window
managers fight over the same windows.

## License

Not decided yet.
