---
title: Команди
description: Усі команди, які розуміє VHSpaces.
---

<!-- Generated from Sources/VHSpacesCore/Commands/CommandSpec.swift by `mise run docs:generate`. Do not edit by hand. -->

Команда — це рядок слів, наприклад `focus left`. Надішліть її з Термінала командою `vhspaces <команда>`; гарячі клавіші й файл налаштувань використовують ті самі команди.

| Команда | Що робить |
| --- | --- |
| `focus <left\|right\|up\|down>` | Переводить фокус на найближче вікно в цьому напрямку. *Заплановано ([#12](https://github.com/VasylHerman/VHSpaces/issues/12)).* |
| `move <left\|right\|up\|down>` | Переміщує вікно у фокусі в цьому напрямку: міняє його місцями із сусіднім або виносить із контейнера. *Заплановано ([#12](https://github.com/VasylHerman/VHSpaces/issues/12)).* |
| `workspace <1-9>` | Перемикає на цей робочий простір. *Заплановано ([#14](https://github.com/VasylHerman/VHSpaces/issues/14)).* |
| `move-node-to-workspace <1-9>` | Надсилає вікно у фокусі на цей робочий простір. *Заплановано ([#14](https://github.com/VasylHerman/VHSpaces/issues/14)).* |
| `layout <h\|v\|toggle>` | Розкладає вікно у фокусі та його сусідів поруч (`h`), одне над одним (`v`) або перемикає між цими варіантами (`toggle`). |
| `toggle-floating` | Виймає вікно у фокусі з розкладки або повертає його назад. *Заплановано ([#39](https://github.com/VasylHerman/VHSpaces/issues/39)).* |
| `reload-config` | Заново читає файл налаштувань. *Заплановано ([#15](https://github.com/VasylHerman/VHSpaces/issues/15)).* |
| `enable` | Знову вмикає керування вікнами, як пункт **Enabled** у меню. |
| `disable` | Вимикає керування вікнами й повертає всі вікна на екран. VHSpaces продовжує працювати. |
| `restore-windows` | Повертає на екран усі керовані вікна, що опинилися за його межами. |
| `debug-state` | Виводить стан віконного менеджера у JSON: дерево, вікна та їхні рамки, фокус, налаштування. |
| `list-windows` | Виводить у JSON усі вікна, які бачить VHSpaces; у тих, які він розкладає, `managed: true`. |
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
