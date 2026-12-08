# VHSpaces

An i3-style tiling window manager for macOS 15+, written in Swift 6 with SwiftPM.
The plan is tracked as GitHub issues and milestones in `VasylHerman/VHSpaces`.

## Commands

All tasks are mise file tasks in `mise/tasks/` (`mise tasks` lists them).

- `mise run check` – build, format lint, Core purity check, tests. **Run it before saying a change is done.**
- `mise run build` / `mise run test` / `mise run format`
- `mise run dev:cert` (once) / `bundle` / `install` / `run` / `kill` / `logs` – signed app in
  `~/Applications/VHSpaces.app`; the dev certificate keeps the Accessibility permission
- `mise run remote:deploy` / `remote:logs` – build here, run on the test Mac
  (`VHSPACES_TEST_HOST` in the uncommitted `mise.local.toml`)
- `mise run remote:check [--skip-deploy] [--apps | --soak [--mixed]]` – smoke check on the test Mac (tiling, workspaces,
  minimize, hide, moving, floating, drag, a second display, shortcuts, config reload, latency,
  panic key, SIGTERM): `Sources/vhspaces-check`, a Swift tool built here and run
  there, never bundled. Temporary config, only TextEdit; it puts the real config back, also when
  the connection drops. Run it after changes to window handling and add a step for new behaviour.
  `--apps` checks real apps instead (Safari, Terminal, Notes, System Settings, Dictionary, TextEdit,
  Finder, Chrome): tiling, cmd-n, the Open panel, leaving a workspace. Run it after changes to
  window classification or sizing; a failing app gets its own issue.
  `--soak [--minutes 60] [--seed N]` keeps TextEdit windows in steady use for an hour and
  compares memory, open files, threads and latency at the start and the end, and checks every
  minute that no window is lost off screen. Run it after changes to the event or reconcile loop.
  `--mixed` adds Terminal and Chrome windows and reports listing time per reconcile and per app.
- `open ~/Applications/VHSpaces.app` is the menu bar app and manages **every** app's windows: only
  on the test Mac. Limit it with `--args --allow com.apple.TextEdit [--dry-run]` (or
  `VHSPACES_ALLOW` for `mise run run`). Inspect it with the CLI in the bundle, also over SSH:
  `~/Applications/VHSpaces.app/Contents/Resources/bin/vhspaces debug-state | jq .`
  (`list-windows`, `enable`, `disable`, `restore-windows`). Each reconcile logs `latency=…ms`
  (event → frames written); keep it under 100 ms. Each command logs `command <name> took=…ms`:
  commands lay out from the windows as last seen and leave the full listing to the reconcile
  after. Each app lists on its own thread; one slower than 20 ms logs `listed <app> in …`.
  Frame writes run there too, without waiting: one slower than 10 ms logs `wrote <app> #id in …`.
  Test with TextEdit documents.
- **No test hooks in the app.** Drive the test Mac from outside with `scripts/test-mac.sh`
  (`screencapture`, `osascript` + System Events: move/minimize/close a window by title, open the
  menu, press keys, an untrusted copy with its own bundle ID). `mise run remote:shot [--menu]`
  copies a screenshot to `.build/shots/`. `mise run remote:unplug [--back]` mirrors the other
  displays onto the main one, which the app sees as unplugging them. SSH has Accessibility
  (`sshd-session`) and Screen Recording (`sshd-keygen-wrapper`) on the test Mac. `check` and `release:build` fail on hooks.
- Config: `~/.config/vhspaces/vhspaces.toml` (or `VHSPACES_CONFIG`), reloaded within a second of
  a change. `--allow`, `--dry-run`, `--gaps` and `VHSPACES_ALLOW` win over it. Remove the test
  Mac's config after testing; `vhspaces debug-state | jq .config` shows which file is in use.
- `--restore-windows [--allow …]` (what a crash turns into) brings off-screen windows back.
  Start every mode with `open`: run from a shell, macOS checks the shell's permission.
- Every new way to stop or crash must still restore windows (`WindowRescue`); `mise run kill`
  escalates SIGTERM → SIGABRT → SIGKILL + `--restore-windows`.
- `osascript` over SSH is blocked by the Automation permission: drive apps with `open` and the
  dev commands instead.
- `mise run ci [--status]` – check + docs build on a clean export of a commit; `--status` reports
  `ci/local` to the PR. Run it after every push.
- `mise run release:prepare` → PR bumping `Version.swift` + `CHANGELOG.md` (git-cliff);
  after merge `mise run release:publish [--final]` → GitHub Release (draft unless `--final`) and,
  with `--final`, the cask in `VasylHerman/homebrew-tap`. `release:build` = universal zip in `dist/`.
  Release along the way: after user-visible changes land (and at least per milestone), so GitHub
  Releases, tags and the Homebrew cask stay in step.
- `mise run docs:dev` / `docs:build` / `docs:deploy` – user docs (Astro Starlight in `docs/`),
  published to GitHub Pages from the `gh-pages` branch

Build through the tasks, not plain `swift build` / `swift test`: `scripts/swift-env.sh` adds the
Swift Testing macro plugin path that SwiftPM misses with Command Line Tools only.

## Architecture

- `VHSpacesCore` – pure logic: tree, layout, commands, config, reconcile. **Foundation only**:
  never import AppKit, Cocoa, ApplicationServices or Carbon (`check` enforces it).
  Everything here is unit tested.
- `VHSpacesApp` – the menu bar app: AppKit, Accessibility (AX), Carbon hotkeys, IPC server.
  Keep it thin glue around Core.
- `vhspaces` – CLI client talking to the app over a Unix socket.
- All window access goes through the `WindowSystem` protocol in Core. Tests use
  `FakeWindowSystem` from `VHSpacesTestSupport` (Foundation only, like Core); never require real
  windows or permissions in unit tests.
- The fake queues events and delivers them only on `deliverEvents()`, like the run loop does for
  AX notifications. Our own `setFrame` calls queue `windowMoved`/`windowResized` too, so tests must
  show that reacting to them does not loop (`deliverEvents(limit:)` stops a runaway loop).
- Geometry uses Accessibility coordinates: global, origin top-left of the main display, y down.
  Compare frames with `Rect.isClose(to:)`, never `==`, when deciding whether to write.

## Swift rules

- Swift 6 language mode, warnings are errors, no external dependencies.
- No force unwrap, `try!` or implicitly unwrapped optionals (swift-format lint enforces it).
- Everything that touches AppKit is `@MainActor`. Accessibility calls wait for the app they ask:
  they run on that app's `AppWorker` thread, never on the main thread, and hand results back.
- C callbacks (AXObserver, Carbon hotkeys) are not isolated: hop with
  `MainActor.assumeIsolated { ... }` inside the callback, pass context through `Unmanaged`.
- No `@unchecked Sendable` or `nonisolated(unsafe)` without a comment explaining why it is safe.
- C globals such as `kAXTrustedCheckOptionPrompt` or `kAXWindowsAttribute` are mutable `var`s to
  Swift 6 and fail the build. Use their documented string values, collected in the `AX` enum in
  `Sources/VHSpacesApp/AX/AXElement.swift`.
- CF types can't be checked with `as?`: compare `CFGetTypeID` first, then `unsafeDowncast`.
- Log with `os.Logger`, subsystem `com.vasylherman.vhspaces`, one category per area
  (`ax`, `tree`, `reconcile`, `hotkey`, `ipc`, `config`).

## Safety

A bug here can rearrange or hide every window the user has.

- Hidden windows must always come back on screen: on quit, SIGTERM, SIGINT and panic.
- Develop with the app allowlist (`VHSPACES_ALLOW`) and dry-run mode.
- Test real window behaviour on the separate test Mac, not the main one: the main Mac runs
  another window manager, and two tiling window managers fight over windows.
- Verify behaviour through `vhspaces debug-state` and the logs, not by guessing. A new command
  is added to `CLICommand.all` and documented in `reference/cli.md` (a test checks both languages).

## Docs

- User docs live in `docs/src/content/docs/` in **English** (root) and **Ukrainian** (`uk/`).
  **Every PR that changes user-visible behaviour updates the matching page in both languages**
  (keys, commands, config, permissions, troubleshooting). Each English page has a `uk/` twin at
  the same path; use the macOS Ukrainian names for system settings.
- Describe only what ships; mark planned behaviour as planned.
- Reference pages for commands, keybindings and config are generated from Core code.

## Repo rules

- Automation is a mise task first. No GitHub Actions workflows until the maintainer asks.

- Never mention other macOS window managers by name in anything public (issues, PRs, commits,
  docs, code). "i3-style" is fine.
- Commits follow Angular / Conventional Commits, lowercase, imperative:
  `feat(core): #8 add tree normalization`. Body lines under 100 characters.
  **`feat`** for new user-visible behaviour (commands, hotkeys, config, UI) → minor bump;
  **`fix`** for bugs and everything else → patch bump; `feat!` / `BREAKING CHANGE:` for breaking
  changes. Releases follow SemVer and the notes are generated from these commits.
- Do not commit or push unless asked. One branch per issue: `fix/<issue>-<slug>`.
- When a plan decision changes, update every affected GitHub issue.
