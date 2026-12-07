---
title: Налаштування
description: Файл налаштувань vhspaces.toml.
sidebar:
  order: 3
---

VHSpaces працює й без файлу налаштувань. Щоб змінити налаштування, створіть
`~/.config/vhspaces/vhspaces.toml` — файл у форматі [TOML](https://toml.io). Усі параметри
перелічено в [довіднику параметрів](../../reference/config/).

## Перечитування

VHSpaces помічає, що ви зберегли файл, і застосовує його протягом секунди. Також можна вибрати
**Reload Config** у меню, натиснути `ctrl-alt-r` або виконати `vhspaces reload-config`.

Якщо у файлі помилка, VHSpaces залишає попередні налаштування й пише, що не так і в якому рядку
(англійською): у меню, у відповіді на `vhspaces reload-config` і в `vhspaces debug-state` у полі
`config.error`. Наприклад:

```text
$ vhspaces reload-config
vhspaces: ~/.config/vhspaces/vhspaces.toml: line 3: unknown setting `gaps.iner`; did you mean `gaps.inner`?; keeping the previous settings
```

## Відступи

Відстань між вікнами та між вікнами й краями екрана в пунктах:

```toml
[gaps]
inner = 12
outer = 0
```

## Клавіші

`[bindings]` змінює [типові клавіші](../../reference/keybindings/): призначте клавіші іншу
[команду](../../reference/commands/), додайте клавішу або вимкніть її значенням `""`. Клавіші,
яких ви не згадали, лишаються типовими. Аварійну клавішу `ctrl-alt-cmd-escape` змінити не можна.

```toml
[bindings]
alt-enter = "layout toggle"       # додаткова клавіша
alt-shift-space = ""              # вимкнути типову клавішу
ctrl-alt-left = "focus left"      # стрілки теж працюють
ctrl-alt-right = "focus right"
```

Клавіші записують як модифікатори й клавішу через `-`: модифікатори — `ctrl`, `alt` (Option),
`shift` і `cmd`; клавіші — літери, цифри, назви на кшталт `slash`, `space`, `enter`, `left` і
`f1`–`f12`.

## Правила для програм

`[[rule]]` діє на нові вікна однієї програми, яку визначає її ідентифікатор (bundle ID). Дізнатися
його можна з `vhspaces list-windows` (`app.bundleID`) або командою
`osascript -e 'id of app "Music"'`.

```toml
# Ніколи не розкладати Системні параметри
[[rule]]
app = "com.apple.systempreferences"
float = true

# Музика завжди відкривається в просторі 9 (без перемикання на нього)
[[rule]]
app = "com.apple.Music"
workspace = 9

# Slack — у просторі з назвою
[[rule]]
app = "com.tinyspeck.slackmacgap"
workspace = "S"
```

Правило діє, коли VHSpaces уперше бачить вікно, тож уже відкритих вікон воно не рухає; щоб
застосувати його до них, перезапустіть VHSpaces.

## Обмеження VHSpaces кількома програмами

Поки ви пробуєте VHSpaces, можна дозволити йому керувати лише деякими програмами або обчислювати
розкладку, нічого не рухаючи:

```toml
allow = ["com.apple.TextEdit"]
dry-run = true
```
