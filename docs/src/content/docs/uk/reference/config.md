---
title: Параметри налаштувань
description: Усі параметри у vhspaces.toml.
---

<!-- Generated from Sources/VHSpacesCore/Config/Config.swift by `mise run docs:generate`. Do not edit by hand. -->

Файл налаштувань — `~/.config/vhspaces/vhspaces.toml`. Усі параметри необов'язкові; без файлу VHSpaces використовує типові значення. Як файл читається й перечитується — у [посібнику з налаштування](../../guides/configuration/).

| Параметр | Тип | Типово | Що робить |
| --- | --- | --- | --- |
| `gaps.inner` | число від 0 до 200 | `8` | Відстань між сусідніми вікнами в пунктах. |
| `gaps.outer` | число від 0 до 200 | `8` | Відстань між вікнами й краями екрана в пунктах. |
| `allow` | список ідентифікаторів програм | `[]` | Керувати вікнами лише цих програм, наприклад `["com.apple.TextEdit"]`. Порожній: усіма. |
| `dry-run` | true або false | `false` | Обчислювати розкладку, але не рухати вікна. Щоб спробувати VHSpaces. |
| `workspaces` | список назв | `["1", …, "9"]` | Робочі простори, які існують завжди, у цьому порядку, навіть порожні, наприклад `["1", "2", "S"]`. Будь-яка інша назва створюється, коли її вжито, і зникає, коли простір порожній і його немає на дисплеї. Назва — до 16 літер, цифр, `-` або `_`; регістр не важить. |
| `[bindings]` | таблиця |  | Клавіші й команди, які вони виконують, наприклад `alt-enter = "layout toggle"`. Вони змінюють або доповнюють типові гарячі клавіші; `""` вимикає клавішу. |
| `[[rule]]` | список таблиць |  | Правило для нових вікон однієї програми: `app` (ідентифікатор програми, обов'язково), `float = true`, щоб не розкладати їх, `workspace = "S"` (або число), щоб відкривати їх у цьому просторі. |

## Приклад

```toml
# ~/.config/vhspaces/vhspaces.toml
workspaces = ["1", "2", "3", "S"]   # always there, in this order

[gaps]
inner = 12
outer = 4

[bindings]
alt-enter = "layout toggle"   # an extra key
alt-slash = ""                # turn a default key off
alt-s = "workspace S"         # a workspace with a name
alt-shift-s = "move-node-to-workspace S"

# System Settings: never tile it
[[rule]]
app = "com.apple.systempreferences"
float = true

# Music: always on workspace 9
[[rule]]
app = "com.apple.Music"
workspace = 9

# Slack: always on workspace S
[[rule]]
app = "com.tinyspeck.slackmacgap"
workspace = "S"
```

## Типові гарячі клавіші

`[bindings]` починається з них; кожна пояснена в [довіднику гарячих клавіш](../keybindings/).

```toml
[bindings]
alt-h = "focus left"
alt-j = "focus down"
alt-k = "focus up"
alt-l = "focus right"
alt-shift-h = "move left"
alt-shift-j = "move down"
alt-shift-k = "move up"
alt-shift-l = "move right"
alt-1 = "workspace 1"
alt-2 = "workspace 2"
alt-3 = "workspace 3"
alt-4 = "workspace 4"
alt-5 = "workspace 5"
alt-6 = "workspace 6"
alt-7 = "workspace 7"
alt-8 = "workspace 8"
alt-9 = "workspace 9"
alt-shift-1 = "move-node-to-workspace 1"
alt-shift-2 = "move-node-to-workspace 2"
alt-shift-3 = "move-node-to-workspace 3"
alt-shift-4 = "move-node-to-workspace 4"
alt-shift-5 = "move-node-to-workspace 5"
alt-shift-6 = "move-node-to-workspace 6"
alt-shift-7 = "move-node-to-workspace 7"
alt-shift-8 = "move-node-to-workspace 8"
alt-shift-9 = "move-node-to-workspace 9"
ctrl-alt-shift-h = "move-workspace-to-display left"
ctrl-alt-shift-j = "move-workspace-to-display down"
ctrl-alt-shift-k = "move-workspace-to-display up"
ctrl-alt-shift-l = "move-workspace-to-display right"
alt-tab = "workspace-back-and-forth"
alt-shift-tab = "move-workspace-to-display next"
ctrl-alt-1 = "summon-workspace 1"
ctrl-alt-2 = "summon-workspace 2"
ctrl-alt-3 = "summon-workspace 3"
ctrl-alt-4 = "summon-workspace 4"
ctrl-alt-5 = "summon-workspace 5"
ctrl-alt-6 = "summon-workspace 6"
ctrl-alt-7 = "summon-workspace 7"
ctrl-alt-8 = "summon-workspace 8"
ctrl-alt-9 = "summon-workspace 9"
ctrl-alt-h = "focus-display left"
ctrl-alt-j = "focus-display down"
ctrl-alt-k = "focus-display up"
ctrl-alt-l = "focus-display right"
alt-slash = "layout tiles horizontal vertical"
alt-comma = "layout accordion horizontal vertical"
alt-minus = "resize width -50"
alt-equal = "resize width +50"
alt-shift-minus = "resize height -50"
alt-shift-equal = "resize height +50"
ctrl-alt-b = "balance"
alt-shift-space = "toggle-floating"
ctrl-alt-r = "reload-config"
```
