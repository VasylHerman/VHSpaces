# Changelog

All notable changes to VHSpaces. Versions follow [SemVer](https://semver.org).

## [0.28.4] - 2026-12-09

### Fixes

- **app:** [#222](https://github.com/VasylHerman/VHSpaces/issues/222) draw the menu bar title as plain monospaced text

## [0.28.3] - 2026-12-09

### Fixes

- **core:** [#219](https://github.com/VasylHerman/VHSpaces/issues/219) track native fullscreen windows vhspaces never saw on the desktop

## [0.28.2] - 2026-12-09

### Fixes

- **core:** [#216](https://github.com/VasylHerman/VHSpaces/issues/216) keep windows on another macos space and switch to native fullscreen ones

## [0.28.1] - 2026-12-09

### Fixes

- **release:** Clear the download mark when homebrew installs vhspaces
- **app:** Draw the menu bar workspaces in the menu bar's own font

## [0.28.0] - 2026-12-09

### Features

- **ipc:** [#210](https://github.com/VasylHerman/VHSpaces/issues/210) add subscribe for status bars

### Fixes

- **dev:** [#206](https://github.com/VasylHerman/VHSpaces/issues/206) give soak windows titles of their own

## [0.27.13] - 2026-12-08

### Fixes

- **ax:** [#200](https://github.com/VasylHerman/VHSpaces/issues/200) write frames on the app's thread without waiting
- **ax:** [#200](https://github.com/VasylHerman/VHSpaces/issues/200) focus, close and fullscreen on the app's thread

## [0.27.12] - 2026-12-08

### Fixes

- **ax:** [#200](https://github.com/VasylHerman/VHSpaces/issues/200) give each app a worker thread for its notifications
- **ax:** [#200](https://github.com/VasylHerman/VHSpaces/issues/200) list every app's windows on its own thread

## [0.27.11] - 2026-12-08

### Fixes

- **ax:** [#195](https://github.com/VasylHerman/VHSpaces/issues/195) log the time the window observer waits for an app
- **ax:** [#197](https://github.com/VasylHerman/VHSpaces/issues/197) register with apps off the main thread

## [0.27.10] - 2026-12-08

### Fixes

- **dev:** [#190](https://github.com/VasylHerman/VHSpaces/issues/190) soak test with terminal and chrome windows
- **core:** [#192](https://github.com/VasylHerman/VHSpaces/issues/192) stop resizing a window that keeps going back to its own size

## [0.27.9] - 2026-12-08

### Fixes

- **dev:** [#183](https://github.com/VasylHerman/VHSpaces/issues/183) add a soak test to the remote check
- **core:** [#187](https://github.com/VasylHerman/VHSpaces/issues/187) lay out commands without listing every app first

### Refactoring

- **core:** [#184](https://github.com/VasylHerman/VHSpaces/issues/184) split reconciler.swift by area

## [0.27.8] - 2026-12-08

### Fixes

- **core:** [#176](https://github.com/VasylHerman/VHSpaces/issues/176) fit windows whose size comes in steps
- **ax:** [#180](https://github.com/VasylHerman/VHSpaces/issues/180) look again at windows shortly after they are created

## [0.27.7] - 2026-12-08

### Fixes

- **dev:** [#174](https://github.com/VasylHerman/VHSpaces/issues/174) check real apps on the test mac
- **ax:** [#175](https://github.com/VasylHerman/VHSpaces/issues/175) float panels that call themselves standard windows

## [0.27.6] - 2026-12-08

### Fixes

- **dev:** [#169](https://github.com/VasylHerman/VHSpaces/issues/169) check shortcuts, config reload and the panic key on the test mac
- **app:** [#171](https://github.com/VasylHerman/VHSpaces/issues/171) stop asking fixed-size windows to resize on every layout change

## [0.27.5] - 2026-12-08

### Fixes

- **dev:** [#162](https://github.com/VasylHerman/VHSpaces/issues/162) add a repeatable smoke check on the test mac
- **dev:** [#165](https://github.com/VasylHerman/VHSpaces/issues/165) check moving, floating and a second display on the test mac
- **app:** [#164](https://github.com/VasylHerman/VHSpaces/issues/164) tile windows within 100 ms after they move

### Documentation

- **dev:** [#164](https://github.com/VasylHerman/VHSpaces/issues/164) note the per-app listing log

## [0.27.4] - 2026-12-08

### Fixes

- **app:** [#159](https://github.com/VasylHerman/VHSpaces/issues/159) stop retrying windows that cannot change size

## [0.27.3] - 2026-12-08

### Fixes

- **core:** [#154](https://github.com/VasylHerman/VHSpaces/issues/154) focus an empty workspace on the next display
- **core:** [#155](https://github.com/VasylHerman/VHSpaces/issues/155) keep the layout of a workspace windows return to

## [0.27.2] - 2026-12-08

### Fixes

- **core:** [#150](https://github.com/VasylHerman/VHSpaces/issues/150) bring minimized windows back to their own workspace

## [0.27.1] - 2026-12-08

### Fixes

- **core:** [#145](https://github.com/VasylHerman/VHSpaces/issues/145) give the space of hidden apps' windows back

## [0.27.0] - 2026-12-08

### Features

- **config:** [#135](https://github.com/VasylHerman/VHSpaces/issues/135) run after-login-command when vhspaces starts at login
- **config:** [#135](https://github.com/VasylHerman/VHSpaces/issues/135) add automatically-unhide-macos-hidden-apps
- **config:** [#135](https://github.com/VasylHerman/VHSpaces/issues/135) add key-mapping presets and custom key names

## [0.26.0] - 2026-12-07

### Features

- **cli:** [#134](https://github.com/VasylHerman/VHSpaces/issues/134) add list-workspaces, list-monitors and list-windows filters
- **config:** [#135](https://github.com/VasylHerman/VHSpaces/issues/135) run on-mode-changed commands when the binding mode switches

## [0.25.0] - 2026-12-07

### Features

- **core:** [#133](https://github.com/VasylHerman/VHSpaces/issues/133) add swap, close, focus-back-and-forth and workspace steps
- **core:** [#133](https://github.com/VasylHerman/VHSpaces/issues/133) add fullscreen and macos-native-fullscreen
- **core:** [#133](https://github.com/VasylHerman/VHSpaces/issues/133) add focus --boundaries and --boundaries-action

## [0.24.0] - 2026-12-07

### Features

- **core:** [#124](https://github.com/VasylHerman/VHSpaces/issues/124) run programs on startup, workspace change and focus change

## [0.23.0] - 2026-12-07

### Features

- **core:** [#123](https://github.com/VasylHerman/VHSpaces/issues/123) set gaps per display

## [0.22.0] - 2026-12-07

### Features

- **core:** [#122](https://github.com/VasylHerman/VHSpaces/issues/122) pin workspaces to displays

## [0.21.0] - 2026-12-07

### Features

- **core:** [#121](https://github.com/VasylHerman/VHSpaces/issues/121) match window rules by app name, title and workspace

## [0.20.3] - 2026-12-07

### Fixes

- **core:** [#87](https://github.com/VasylHerman/VHSpaces/issues/87) give windows their minimum size instead of overlapping

## [0.20.2] - 2026-12-07

### Fixes

- **app:** [#116](https://github.com/VasylHerman/VHSpaces/issues/116) show workspace names in a monospaced font in the menu bar

## [0.20.1] - 2026-12-07

### Fixes

- **core:** [#88](https://github.com/VasylHerman/VHSpaces/issues/88) show a hidden workspace on its last display

## [0.20.0] - 2026-12-07

### Features

- **core:** [#81](https://github.com/VasylHerman/VHSpaces/issues/81) add binding modes, multi-command keys and service commands

## [0.19.0] - 2026-12-07

### Features

- **core:** [#98](https://github.com/VasylHerman/VHSpaces/issues/98) move the mouse pointer to the display that gets focus

## [0.18.0] - 2026-12-07

### Features

- **core:** [#96](https://github.com/VasylHerman/VHSpaces/issues/96) add run-callback on-window-detected

## [0.17.0] - 2026-12-07

### Features

- **config:** [#99](https://github.com/VasylHerman/VHSpaces/issues/99) add accordion-padding
- **config:** [#95](https://github.com/VasylHerman/VHSpaces/issues/95) set the layout new workspaces start with
- **core:** [#97](https://github.com/VasylHerman/VHSpaces/issues/97) add resize smart and smart-opposite

## [0.16.0] - 2026-12-07

### Features

- **config:** [#100](https://github.com/VasylHerman/VHSpaces/issues/100) read the common tiling config format (**breaking**)

## [0.15.0] - 2026-12-07

### Features

- **core:** [#78](https://github.com/VasylHerman/VHSpaces/issues/78) add workspace-back-and-forth on alt-tab

## [0.14.0] - 2026-12-07

### Features

- **app:** [#92](https://github.com/VasylHerman/VHSpaces/issues/92) list workspaces with their apps in the menu

## [0.13.0] - 2026-12-07

### Features

- **core:** [#79](https://github.com/VasylHerman/VHSpaces/issues/79) follow the focused window and clicks across displays

## [0.12.1] - 2026-12-07

### Fixes

- **app:** [#84](https://github.com/VasylHerman/VHSpaces/issues/84) separate displays in the menu bar title with a bar

## [0.12.0] - 2026-12-07

### Features

- **core:** [#77](https://github.com/VasylHerman/VHSpaces/issues/77) add named workspaces and two-key layout defaults (**breaking**)

## [0.11.0] - 2026-12-07

### Features

- **core:** [#74](https://github.com/VasylHerman/VHSpaces/issues/74) move workspaces between displays, summon them, focus a display

## [0.10.0] - 2026-12-07

### Features

- **app:** [#71](https://github.com/VasylHerman/VHSpaces/issues/71) show the workspace of every display in the menu bar

## [0.9.1] - 2026-12-07

### Fixes

- **app:** [#68](https://github.com/VasylHerman/VHSpaces/issues/68) keep the menu bar workspace number current

## [0.9.0] - 2026-12-07

### Features

- **app:** [#18](https://github.com/VasylHerman/VHSpaces/issues/18) add launch at login to the menu
- **core:** [#17](https://github.com/VasylHerman/VHSpaces/issues/17) add resize and balance with weighted splits
- **core:** [#16](https://github.com/VasylHerman/VHSpaces/issues/16) show a workspace on every display
- **core:** [#17](https://github.com/VasylHerman/VHSpaces/issues/17) add the accordion layout

### Fixes

- **docs:** [#22](https://github.com/VasylHerman/VHSpaces/issues/22) explain updating and uninstalling step by step
- **docs:** [#22](https://github.com/VasylHerman/VHSpaces/issues/22) build the docs without warnings and check translations
- **core:** [#16](https://github.com/VasylHerman/VHSpaces/issues/16) park hidden windows away from other displays
- **core:** [#16](https://github.com/VasylHerman/VHSpaces/issues/16) bring back the workspace a display showed last
- **test:** [#16](https://github.com/VasylHerman/VHSpaces/issues/16) add remote:unplug to simulate unplugging displays

## [0.8.0] - 2026-12-06

### Features

- **core:** [#49](https://github.com/VasylHerman/VHSpaces/issues/49) hide dialogs and panels with their workspace

## [0.7.1] - 2026-12-06

### Fixes

- **app:** Keep the config error in the menu short
- **release:** Leave extended attributes out of the release zip

## [0.7.0] - 2026-12-06

### Features

- **config:** [#15](https://github.com/VasylHerman/VHSpaces/issues/15) add the vhspaces.toml config file with hot reload

## [0.6.0] - 2026-12-06

### Features

- **core:** [#39](https://github.com/VasylHerman/VHSpaces/issues/39) add floating windows and toggle-floating

## [0.5.0] - 2026-12-06

### Features

- **core:** [#14](https://github.com/VasylHerman/VHSpaces/issues/14) add virtual workspaces 1-9

## [0.4.0] - 2026-12-06

### Features

- **core:** [#12](https://github.com/VasylHerman/VHSpaces/issues/12) add directional focus and move
- **app:** [#13](https://github.com/VasylHerman/VHSpaces/issues/13) add global keybindings with i3-style defaults

## [0.3.0] - 2026-12-06

### Features

- **core:** [#11](https://github.com/VasylHerman/VHSpaces/issues/11) add command model, parser and layout command

### Fixes

- **docs:** [#22](https://github.com/VasylHerman/VHSpaces/issues/22) add the brew trust step to the homebrew install
- **app:** [#4](https://github.com/VasylHerman/VHSpaces/issues/4) grey out restore without permission, add screenshot dev tools
- **app:** [#4](https://github.com/VasylHerman/VHSpaces/issues/4) remove test hooks from the app

## [0.2.0] - 2026-12-06

### Features

- **ipc:** [#10](https://github.com/VasylHerman/VHSpaces/issues/10) add ipc socket, cli client and debug-state
- **app:** [#5](https://github.com/VasylHerman/VHSpaces/issues/5) restore windows on quit, crash and panic hotkey
- **app:** [#4](https://github.com/VasylHerman/VHSpaces/issues/4) add menu bar app and accessibility onboarding

### Fixes

- **docs:** [#22](https://github.com/VasylHerman/VHSpaces/issues/22) mark releases as early previews instead of not released
- **build:** [#19](https://github.com/VasylHerman/VHSpaces/issues/19) title releases with the tag only
- **ax:** [#7](https://github.com/VasylHerman/VHSpaces/issues/7) add accessibility window system
- **core:** [#9](https://github.com/VasylHerman/VHSpaces/issues/9) add reconcile loop and window event observation

## [0.1.0] - 2026-12-06

### Fixes

- **build:** [#1](https://github.com/VasylHerman/VHSpaces/issues/1) add swiftpm skeleton with mise tasks
- **ci:** [#3](https://github.com/VasylHerman/VHSpaces/issues/3) add local ci mise task
- **docs:** [#22](https://github.com/VasylHerman/VHSpaces/issues/22) add user docs site for github pages
- **docs:** [#22](https://github.com/VasylHerman/VHSpaces/issues/22) add ukrainian docs and track mise.toml
- **build:** [#2](https://github.com/VasylHerman/VHSpaces/issues/2) add signed app bundle and test mac deploy
- **build:** [#19](https://github.com/VasylHerman/VHSpaces/issues/19) add release pipeline with semver and homebrew cask
- **core:** [#6](https://github.com/VasylHerman/VHSpaces/issues/6) add window system protocol and fake window system
- **core:** [#8](https://github.com/VasylHerman/VHSpaces/issues/8) add tiling tree and layout engine
- **build:** [#19](https://github.com/VasylHerman/VHSpaces/issues/19) release along the way, not as pre-releases

