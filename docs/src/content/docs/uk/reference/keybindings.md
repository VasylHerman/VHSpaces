---
title: Гарячі клавіші
description: Клавіші, на які реагує VHSpaces, і команди, які вони виконують.
---

<!-- Generated from Sources/VHSpacesCore/Commands/Keybinding.swift by `mise run docs:generate`. Do not edit by hand. -->

VHSpaces реагує на ці клавіші в усіх програмах, поки керує вікнами. Коли ви його вимкнете (пункт **Enabled** у меню або `vhspaces disable`), клавіші знову працюють як зазвичай. Кожна клавіша виконує [команду](../commands/), так само як `vhspaces <команда>`.

`alt` — це клавіша Option (⌥). Літери означають клавішу на цьому місці американської клавіатури, яке б джерело вводу не було вибране: `alt-h` — та сама клавіша в українській розкладці.

| Клавіші | Команда | Що робить |
| --- | --- | --- |
| `alt-h` `alt-j` `alt-k` `alt-l` | `focus <left\|right\|up\|down>` | Переводить фокус на найближче вікно в цьому напрямку. На краю екрана нічого не робить. |
| `alt-shift-h` `alt-shift-j` `alt-shift-k` `alt-shift-l` | `move <left\|right\|up\|down>` | Переміщує вікно у фокусі в цьому напрямку: міняє його місцями із сусіднім вікном, переносить у сусідній контейнер або виносить зі свого контейнера. |
| `alt-1` … `alt-9` | `workspace <1-9>` | Перемикає на цей робочий простір. *Заплановано ([#14](https://github.com/VasylHerman/VHSpaces/issues/14)).* |
| `alt-shift-1` … `alt-shift-9` | `move-node-to-workspace <1-9>` | Надсилає вікно у фокусі на цей робочий простір. *Заплановано ([#14](https://github.com/VasylHerman/VHSpaces/issues/14)).* |
| `alt-slash` | `layout toggle` | Розкладає вікно у фокусі та його сусідів поруч (`h`), одне над одним (`v`) або перемикає між цими варіантами (`toggle`). |
| `alt-shift-space` | `toggle-floating` | Виймає вікно у фокусі з розкладки або повертає його назад. *Заплановано ([#39](https://github.com/VasylHerman/VHSpaces/issues/39)).* |
| `alt-shift-r` | `reload-config` | Заново читає файл налаштувань. *Заплановано ([#15](https://github.com/VasylHerman/VHSpaces/issues/15)).* |
| `ctrl-alt-cmd-escape` | | **Аварійна клавіша:** повертає всі вікна на екран і закриває VHSpaces. Працює в будь-якому стані, змінити її не можна. |

## Якщо клавіша не працює

Можливо, ці клавіші вже зайняла інша програма. Тоді VHSpaces показує їх у своєму меню (**Keys taken by other apps**) і в `vhspaces debug-state` у полі `keybindings.failed`; інші клавіші працюють. Закрийте ту програму або змініть її скорочення, а тоді вимкніть і знову ввімкніть VHSpaces.

Зміну клавіш у файлі налаштувань заплановано ([#15](https://github.com/VasylHerman/VHSpaces/issues/15)).
