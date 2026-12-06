---
title: Збірка з вихідного коду
description: Зберіть, підпишіть і запустіть VHSpaces самостійно. Для розробників і тестувальників.
sidebar:
  order: 3
---

Ця сторінка для розробників і тестувальників. Щоб користуватися VHSpaces,
[встановіть реліз](../installation/): інструменти розробника не потрібні.

## Вимоги

- macOS 15 або новіша
- Command Line Tools (`xcode-select --install`) або Xcode зі Swift 6.2 чи новішим
- [mise](https://mise.jdx.dev) для запуску задач проєкту

## Збірка з вихідного коду

```sh
git clone https://github.com/VasylHerman/VHSpaces.git
cd VHSpaces
mise run check       # зібрати й запустити тести
mise run dev:cert    # один раз: створити локальний сертифікат підпису "VHSpaces Dev"
mise run run         # зібрати, підписати, встановити в ~/Applications і запустити
```

`mise run dev:cert` створює самопідписаний сертифікат в окремій зв'язці ключів у
`~/.local/share/vhspaces-dev/`. Вашу основну зв'язку ключів він не чіпає. Кожна збірка підписується
цим сертифікатом, тож macOS зберігає дозвіл Accessibility, коли ви встановлюєте новішу збірку.

Застосунок встановлюється в `~/Applications/VHSpaces.app`. Надайте йому дозвіл Accessibility, як
описано в розділі [Встановлення](../installation/#дозвіл-accessibility).

## Релізна збірка

`mise run release:build` збирає універсальний (Apple Silicon + Intel) релізний zip у `dist/` з чистого
експорту коміту, так само, як збираються опубліковані релізи.
