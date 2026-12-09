---
title: Configuration
description: The vhspaces.toml config file.
sidebar:
  order: 3
---

VHSpaces works without a config file. To change its settings, create
`~/.config/vhspaces/vhspaces.toml`, a [TOML](https://toml.io) file. Every option is listed in the
[Config reference](../../reference/config/).

The file uses the config format common to macOS tiling window managers. If you already have such a
config, link it instead of writing a new one, and everything VHSpaces supports works as before:

```sh
mkdir -p ~/.config/vhspaces
ln -s ~/path/to/your/existing-config.toml ~/.config/vhspaces/vhspaces.toml
```

Settings and commands VHSpaces does not support yet are read and left alone, never an error: the
menu lists them under **Config: N not supported yet, ignored**, and so does `vhspaces
reload-config`.

A config file replaces the defaults: only the keys it binds work, and the gaps are 0 unless it
sets them. Without a file, VHSpaces uses its [default keys](../../reference/keybindings/).

## Reloading

VHSpaces notices when you save the file and uses it within a second. You can also choose
**Reload Config** in the menu or run `vhspaces reload-config`.

If the file has a mistake, VHSpaces keeps the settings it had and says what is wrong and on
which line: in the menu, in the answer to `vhspaces reload-config`, and in `vhspaces debug-state`
under `config.error`. For example:

```text
$ vhspaces reload-config
vhspaces: ~/.config/vhspaces/vhspaces.toml: line 3: `gaps.outer.left` must be from 0 to 200, not 500; keeping the previous settings
```

## Workspaces

`persistent-workspaces` lists the workspaces that always exist, even when empty, in the order the
menu shows them. Any other workspace exists while it has windows or is on a display.

```toml
config-version = 2
persistent-workspaces = ["1", "2", "3", "S"]
```

Without `config-version = 2`, the workspaces your keys name (`workspace S`,
`move-node-to-workspace S`) always exist instead.

## Gaps

Space between windows, and between the windows and the edges of the screen, in points:

```toml
[gaps]
inner.horizontal = 12   # between windows side by side
inner.vertical = 12     # between stacked windows
outer.left = 8
outer.bottom = 8
outer.top = 8
outer.right = 8
```

A gap can differ per display. List the displays first, then the value for the others:

```toml
[gaps]
outer.top = [{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]
inner.horizontal = [{ monitor.secondary = 4 }, 12]
```

A display is `main`, `secondary` (the first other display, left to right), a number (left to
right, from 1), or a pattern found in its name, such as `'DELL'`. For each gap, the first entry
that names a display applies to it.

## Keys

`[mode.main.binding]` lists every key and the [command](../../reference/commands/) it runs. The
panic key `ctrl-alt-cmd-esc` is always there and cannot be changed.

```toml
[mode.main.binding]
alt-h = 'focus left'
alt-shift-h = 'move left'
alt-enter = 'layout tiles horizontal vertical'
alt-1 = 'workspace 1'
alt-shift-1 = 'move-node-to-workspace 1'
ctrl-alt-left = 'focus left'      # arrows work too
```

Keys are written as modifiers and a key joined by `-`: the modifiers are `ctrl`, `alt` (Option),
`shift` and `cmd`; keys are letters, digits, names such as `slash`, `space`, `enter`, `esc`,
`left`, and `f1` to `f12`.

A key can run several commands in order: `alt-r = ['reload-config', 'balance']`.

Key names mean the keys of a US (QWERTY) keyboard, whatever layout is selected: `alt-h` is the
key where H is on QWERTY. On another layout, say which one with `key-mapping`, and the names
follow it:

```toml
key-mapping.preset = 'dvorak'      # or 'colemak'; 'qwerty' is the default

# Or name keys yourself, by the US key at the same place; keys with other letters need quotes
[key-mapping.key-notation-to-key-code]
"й" = 'q'
"ц" = 'w'

[mode.main.binding]
"alt-й" = 'workspace 1'
```

### Binding modes

A binding mode is a second set of keys, for commands you use now and then. `mode <name>` switches
to the keys of `[mode.<name>.binding]` in place of the main ones, and `mode main` switches back.
While a mode is on, the menu bar shows its name, such as `1 │ 2  [service]`. Keys in a mode may
have no modifier, as they are taken only for that moment:

```toml
[mode.main.binding]
alt-shift-semicolon = 'mode service'

[mode.service.binding]
esc = ['reload-config', 'mode main']
r = ['flatten-workspace-tree', 'mode main']          # reset the layout
f = ['layout floating tiling', 'mode main']          # float or tile the window
backspace = ['close-all-windows-but-current', 'mode main']
alt-shift-h = ['join-with left', 'mode main']        # stack below the window on the left
```

Reloading the config goes back to `main`. `on-mode-changed` runs commands on every switch, for
example to show the mode in a status bar (see [Running programs](#running-programs)).

## Rules for apps

An `[[on-window-detected]]` rule applies to the new windows of one app, found by its bundle ID.
`run` either sends them to a workspace or floats them. Find an app's bundle ID with
`vhspaces list-windows` (`app.bundleID`) or `osascript -e 'id of app "Music"'`.

```toml
# Never tile System Settings
[[on-window-detected]]
if.app-id = 'com.apple.systempreferences'
run = 'layout floating'

# Music always opens on workspace 9 (without switching to it)
[[on-window-detected]]
if.app-id = 'com.apple.Music'
run = 'move-node-to-workspace 9'
```

Besides `if.app-id`, a rule can match the app's name or the window's title with a regular
expression (found anywhere in it, case ignored), and the workspace the window opens on. Every
condition of a rule must hold:

```toml
# Every chat app's windows go to workspace C
[[on-window-detected]]
if.app-name-regex-substring = 'slack|telegram|whatsapp'
run = 'move-node-to-workspace C'

# Picture in picture floats
[[on-window-detected]]
if.window-title-regex-substring = '^picture.in.picture$'
run = 'layout floating'
```

The first rule that matches applies. With `check-further-callbacks = true` in it, the rules after
it that match apply too: any of them can float the window, and the last workspace wins.

A rule applies when VHSpaces first sees a window. To send windows that are already open back
where the rules say, run `vhspaces run-callback --for-every-window on-window-detected`, or bind it
to a key:

```toml
[mode.main.binding]
ctrl-alt-r = 'run-callback --for-every-window on-window-detected'
```

## Running programs

VHSpaces can run programs and commands when something happens, for example to keep a status bar
such as SketchyBar in step with the workspaces:

```toml
# Once, when VHSpaces starts managing windows
after-startup-command = ['exec-and-forget sketchybar']

# Once, before those, only when VHSpaces starts at login
after-login-command = ['exec-and-forget open -a Mail']

# On every workspace change, with the new and the previous workspace in the environment
exec-on-workspace-change = ['/bin/bash', '-c',
    'sketchybar --trigger workspace_change FOCUSED=$VHSPACES_FOCUSED_WORKSPACE PREV=$VHSPACES_PREV_WORKSPACE']

# Whenever another window gets focus
on-focus-changed = ['move-mouse window-lazy-center']

# Whenever the `mode` command switches the binding mode
on-mode-changed = ['exec-and-forget sketchybar --trigger mode_change MODE=$VHSPACES_MODE']
```

- `after-login-command`, `after-startup-command`, `on-focus-changed` and `on-mode-changed` take
  [commands](../../reference/commands/); `exec-and-forget <shell command>` runs a command with
  `/bin/bash -c` without waiting, with the binding mode in `VHSPACES_MODE`.
- `exec-on-workspace-change` is a program and its arguments, run directly (use `/bin/bash -c` for
  a shell). `VHSPACES_FOCUSED_WORKSPACE` and `VHSPACES_PREV_WORKSPACE` hold the workspaces; scripts
  written for another window manager need these names. A program still running after 10 seconds
  is stopped.
- Programs run after the change, never holding up VHSpaces, with Homebrew's folders on their
  `PATH`. Their output is discarded.

### Asking VHSpaces from a status bar

A status bar or a script asks VHSpaces what there is with the query
[commands](../../reference/commands/), which print one line per item:

```sh
vhspaces list-workspaces --all                  # 1 … 9 and any other workspace with windows
vhspaces list-workspaces --monitor focused --empty no
vhspaces list-windows --workspace focused --format '%{app-name}: %{window-title}'
vhspaces list-windows --focused --json          # every field, as JSON
vhspaces list-monitors                          # 1 | LG HDR 4K, numbered left to right
```

- `list-windows` takes `--all`, `--focused` or `--workspace <name|focused|visible>`;
  `list-workspaces` takes `--all`, `--focused` or `--monitor <focused|all|N>`, then
  `--empty yes|no` and `--visible yes|no`.
- `--format` fields: `%{window-id}`, `%{window-title}`, `%{app-name}`, `%{app-bundle-id}`,
  `%{app-pid}`, `%{workspace}`, `%{workspace-is-focused}`, `%{workspace-is-visible}`,
  `%{monitor-id}`, `%{monitor-name}` and `%{monitor-is-main}`, each where it applies.
- A workspace that is not shown belongs to the display it comes back on: the one it is pinned to,
  or the one it was last shown on.
- Scripts written for another window manager work once they call `vhspaces` and read the
  `VHSPACES_*` variables above.

### Following VHSpaces as it changes

`vhspaces subscribe` keeps running and prints one JSON line per event, so a status bar follows
VHSpaces over one connection instead of starting a program for every change. The first lines
give the current state, so the bar starts right.

```sh
vhspaces subscribe all     # or some of: workspace-changed focus-changed mode-changed
```

```json
{"event":"workspace-changed","previous-workspace":"1","workspace":"2"}
{"app-bundle-id":"com.apple.Safari","app-name":"Safari","event":"focus-changed","window-id":42,"window-title":"Start Page","workspace":"2"}
{"event":"mode-changed","mode":"service"}
```

- `focus-changed` comes once for a quick run of focus changes, with the last window; with no
  window focused, its window fields are `null`.
- It ends when VHSpaces quits, with exit code `69`: a bar that runs it in a loop picks up again
  after a restart.

## Trying VHSpaces on some apps only

While trying VHSpaces out, you can let it manage only some apps, or work out the layout without
moving anything. These are options of the app, not of the config file:

```sh
open ~/Applications/VHSpaces.app --args --allow com.apple.TextEdit --dry-run
```
