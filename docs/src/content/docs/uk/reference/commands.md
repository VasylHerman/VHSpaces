---
title: Команди
description: Усі команди, які розуміє VHSpaces.
---

<!-- Generated from Sources/VHSpacesCore/Commands/CommandSpec.swift by `mise run docs:generate`. Do not edit by hand. -->

Команда — це рядок слів, наприклад `focus left`. Надішліть її з Термінала командою `vhspaces <команда>`; гарячі клавіші й файл налаштувань використовують ті самі команди.

| Команда | Що робить |
| --- | --- |
| `focus <left\|right\|up\|down>` | Переводить фокус на найближче вікно в цьому напрямку. На краю екрана нічого не робить. |
| `move <left\|right\|up\|down>` | Переміщує вікно у фокусі в цьому напрямку: міняє його місцями із сусіднім вікном, переносить у сусідній контейнер або виносить зі свого контейнера. |
| `workspace <1-9>` | Перемикає на цей робочий простір. |
| `move-node-to-workspace <1-9>` | Надсилає вікно у фокусі на цей робочий простір. |
| `layout <h\|v\|toggle\|accordion\|tiles>` | Розкладає вікно у фокусі та його сусідів поруч (`h`), одне над одним (`v`) або перемикає між цими варіантами (`toggle`). `accordion` кладе їх одне на одне, кожне трохи зсунуте, щоб було видно краї інших; `tiles` знову розкладає їх. |
| `resize <width\|height> <+N\|-N>` | Робить вікно у фокусі ширшим чи вищим (`+N`) або вужчим чи нижчим (`-N`) на N точок. Місце береться в сусідніх вікон. Якщо вікно вже займає всю ширину чи висоту, змінюється розмір його контейнера. |
| `balance` | Знову робить вікна поточного робочого простору однакового розміру. |
| `toggle-floating` | Виймає вікно у фокусі з розкладки або повертає його назад. |
| `reload-config` | Заново читає файл налаштувань. |
| `enable` | Знову вмикає керування вікнами, як пункт **Enabled** у меню. |
| `disable` | Вимикає керування вікнами й повертає всі вікна на екран. VHSpaces продовжує працювати. |
| `restore-windows` | Повертає на екран усі керовані вікна, що опинилися за його межами. |
| `debug-state` | Виводить стан віконного менеджера у JSON: дерево, вікна та їхні рамки, фокус, налаштування. |
| `list-windows` | Виводить у JSON усі вікна, які бачить VHSpaces; у тих, якими він керує, `managed: true`, а в тих, які він не розкладає, `floating: true`. |
| `ping` | Перевіряє, що VHSpaces запущено, і виводить його версію. |

## Помилки

VHSpaces відхиляє команду, якої не розуміє, і пояснює чому (англійською):

```text
$ vhspaces focsu left
vhspaces: unknown command 'focsu'; did you mean 'focus'?
$ vhspaces focus
vhspaces: focus takes 1 argument, got 0; usage: focus <left|right|up|down>
$ vhspaces focus west
vhspaces: focus: 'west' is not a valid direction; use left, right, up or down
$ vhspaces workspace 10
vhspaces: workspace: '10' is not a valid workspace; use a number from 1 to 9
```
