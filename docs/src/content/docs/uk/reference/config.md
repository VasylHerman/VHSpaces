---
title: Параметри налаштувань
description: Усі параметри у vhspaces.toml.
---

<!-- Generated from Sources/VHSpacesCore/Config/Config.swift by `mise run docs:generate`. Do not edit by hand. -->

Файл налаштувань — `~/.config/vhspaces/vhspaces.toml`, у форматі, поширеному серед віконних менеджерів macOS із розкладанням вікон. Усі параметри необов'язкові; без файлу VHSpaces використовує типові значення, а файл їх замінює. Параметри, яких тут немає, читаються й пропускаються. Як файл читається й перечитується — у [посібнику з налаштування](../../guides/configuration/).

| Параметр | Тип | Типово | Що робить |
| --- | --- | --- | --- |
| `config-version` | 1 або 2 | `1` | З 1 завжди існують робочі простори, які називають ваші клавіші (якщо їх не перелічує `persistent-workspaces`); з 2 — лише ті, що в `persistent-workspaces`. |
| `persistent-workspaces` | список назв |  | Робочі простори, які існують завжди, у цьому порядку, навіть порожні, наприклад `["1", "2", "S"]`. Будь-яка інша назва створюється, коли її вжито, і зникає, коли простір порожній і його немає на дисплеї. Назва — до 16 літер, цифр, `-` або `_`; регістр не важить. |
| `[gaps]` | числа від 0 до 200 | `0` | Відстань у пунктах між вікнами поруч (`inner.horizontal`) і одне над одним (`inner.vertical`) та біля кожного краю екрана (`outer.left`, `outer.right`, `outer.top`, `outer.bottom`). Число або список, що відрізняється для дисплеїв: `[{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]`, де останнє звичайне число — для решти дисплеїв. |
| `default-root-container-layout` | 'tiles' або 'accordion' | `'tiles'` | Як робочий простір розкладає вікна, коли отримує перше. Клавіші `layout` усе одно змінюють це. |
| `default-root-container-orientation` | 'horizontal', 'vertical' або 'auto' | `'auto'` | Поруч, одне над одним або `auto`: поруч на дисплеї, ширшому за висоту, одне над одним — на вищому. |
| `accordion-padding` | число від 0 до 200 | `30` | На скільки пунктів кожне вікно акордеона зсунуте від попереднього, щоб було видно краї інших. На малому екрані менше, щоб кожне вікно мало більшу частину місця. |
| `[mode.main.binding]` | таблиця |  | Клавіші й команди, які вони виконують, наприклад `alt-h = 'focus left'`, або список команд, що виконуються по черзі. Діють лише ці клавіші: без файла налаштувань VHSpaces використовує свої типові. |
| `[mode.<name>.binding]` | таблиця |  | Клавіші режиму, на які `mode <name>` замінює основні до `mode main`. Тут клавіші можуть бути без модифікатора, як `esc` чи `r`. |
| `[[on-window-detected]]` | список таблиць |  | Правило для нових вікон: умови `if.app-id` (ідентифікатор програми), `if.app-name-regex-substring`, `if.window-title-regex-substring` і `if.workspace`, які мають справджуватися всі, та `run` — або `move-node-to-workspace <name>`, щоб відкривати їх у цьому просторі, або `layout floating`, щоб не розкладати їх. Діє перше правило, що підходить; з `check-further-callbacks = true` — і наступні, що підходять. |
| `on-focused-monitor-changed` | `['move-mouse monitor-lazy-center']` або `[]` | `[]` | Коли клавіша чи команда переводить фокус на інший дисплей, переносити вказівник миші в його центр, якщо він ще не на цьому дисплеї. Клацання мишею його не переносять. |
| `[workspace-to-monitor-force-assignment]` | таблиця |  | Закріплює простори за дисплеями: `<workspace> = 'main'`, `'secondary'`, номер від 1 (зліва направо), шаблон назви дисплея або їх список; діє перший під'єднаний. Закріплений простір завжди показується там і не переноситься. |
| `after-startup-command` | список команд | `[]` | Команди, що виконуються один раз, коли VHSpaces починає керувати вікнами, як-от `exec-and-forget sketchybar`. |
| `after-login-command` | список команд | `[]` | Команди, що виконуються один раз перед `after-startup-command`, лише коли VHSpaces запускається під час входу в систему. |
| `exec-on-workspace-change` | програма й аргументи | `[]` | Програма, що запускається під час кожної зміни простору, з `VHSPACES_FOCUSED_WORKSPACE` і `VHSPACES_PREV_WORKSPACE` у середовищі; зупиняється через 10 секунд. |
| `on-focus-changed` | список команд | `[]` | Команди, що виконуються щоразу, коли фокус переходить до іншого вікна, як-от `move-mouse window-lazy-center`. |
| `on-mode-changed` | список команд | `[]` | Команди, що виконуються щоразу, коли команда `mode` перемикає режим клавіш; `exec-and-forget` отримує новий режим у `VHSPACES_MODE`. |
| `key-mapping.preset` | текст | `'qwerty'` | Розкладка, якій відповідають назви клавіш у прив'язках: `'qwerty'`, `'dvorak'` або `'colemak'`. |
| `key-mapping.key-notation-to-key-code` | таблиця |  | Ваші власні назви клавіш, кожна для клавіші на місці американської: `"й" = 'q'`. Діють разом із назвами розкладки. |
| `automatically-unhide-macos-hidden-apps` | true або false | `false` | Одразу знову показувати програму, приховану через cmd-h, щоб її вікна лишалися в розкладці. Лише програми, якими керує VHSpaces. |
| `start-at-login` | true або false |  | Запускати VHSpaces під час входу в систему, як Launch at Login у меню. |

## Приклад

```toml
# ~/.config/vhspaces/vhspaces.toml
config-version = 2
persistent-workspaces = ["1", "2", "3", "S"]   # always there, in this order
# the mouse pointer follows focus to another display
on-focused-monitor-changed = ['move-mouse monitor-lazy-center']

[gaps]
inner.horizontal = 8
inner.vertical = 8
outer.left = 8
outer.bottom = 8
outer.top = 8
outer.right = 8

[mode.main.binding]
alt-h = 'focus left'
alt-l = 'focus right'
alt-shift-h = 'move left'
alt-shift-l = 'move right'
alt-slash = 'layout tiles horizontal vertical'
alt-comma = 'layout accordion horizontal vertical'
alt-1 = 'workspace 1'
alt-s = 'workspace S'
alt-shift-1 = 'move-node-to-workspace 1'
alt-shift-s = 'move-node-to-workspace S'
alt-tab = 'workspace-back-and-forth'
alt-shift-tab = 'move-workspace-to-monitor --wrap-around next'

# System Settings: never tile it
[[on-window-detected]]
if.app-id = 'com.apple.systempreferences'
run = 'layout floating'

# Slack: always on workspace S
[[on-window-detected]]
if.app-id = 'com.tinyspeck.slackmacgap'
run = 'move-node-to-workspace S'
```

## Типові гарячі клавіші

Ці клавіші діють без файлу налаштувань. Щоб зберегти їх із файлом, скопіюйте їх у нього; кожна пояснена в [довіднику гарячих клавіш](../keybindings/).

```toml
[mode.main.binding]
alt-h = 'focus left'
alt-j = 'focus down'
alt-k = 'focus up'
alt-l = 'focus right'
alt-shift-h = 'move left'
alt-shift-j = 'move down'
alt-shift-k = 'move up'
alt-shift-l = 'move right'
alt-1 = 'workspace 1'
alt-2 = 'workspace 2'
alt-3 = 'workspace 3'
alt-4 = 'workspace 4'
alt-5 = 'workspace 5'
alt-6 = 'workspace 6'
alt-7 = 'workspace 7'
alt-8 = 'workspace 8'
alt-9 = 'workspace 9'
alt-shift-1 = 'move-node-to-workspace 1'
alt-shift-2 = 'move-node-to-workspace 2'
alt-shift-3 = 'move-node-to-workspace 3'
alt-shift-4 = 'move-node-to-workspace 4'
alt-shift-5 = 'move-node-to-workspace 5'
alt-shift-6 = 'move-node-to-workspace 6'
alt-shift-7 = 'move-node-to-workspace 7'
alt-shift-8 = 'move-node-to-workspace 8'
alt-shift-9 = 'move-node-to-workspace 9'
ctrl-alt-shift-h = 'move-workspace-to-monitor left'
ctrl-alt-shift-j = 'move-workspace-to-monitor down'
ctrl-alt-shift-k = 'move-workspace-to-monitor up'
ctrl-alt-shift-l = 'move-workspace-to-monitor right'
alt-tab = 'workspace-back-and-forth'
alt-shift-tab = 'move-workspace-to-monitor --wrap-around next'
ctrl-alt-1 = 'summon-workspace 1'
ctrl-alt-2 = 'summon-workspace 2'
ctrl-alt-3 = 'summon-workspace 3'
ctrl-alt-4 = 'summon-workspace 4'
ctrl-alt-5 = 'summon-workspace 5'
ctrl-alt-6 = 'summon-workspace 6'
ctrl-alt-7 = 'summon-workspace 7'
ctrl-alt-8 = 'summon-workspace 8'
ctrl-alt-9 = 'summon-workspace 9'
ctrl-alt-h = 'focus-monitor left'
ctrl-alt-j = 'focus-monitor down'
ctrl-alt-k = 'focus-monitor up'
ctrl-alt-l = 'focus-monitor right'
alt-slash = 'layout tiles horizontal vertical'
alt-comma = 'layout accordion horizontal vertical'
alt-minus = 'resize smart -50'
alt-equal = 'resize smart +50'
alt-shift-minus = 'resize smart-opposite -50'
alt-shift-equal = 'resize smart-opposite +50'
ctrl-alt-b = 'balance'
alt-shift-space = 'toggle-floating'
ctrl-alt-r = 'reload-config'
```
