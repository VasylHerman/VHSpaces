---
title: Встановлення
description: Встановіть VHSpaces і надайте йому дозвіл Accessibility.
sidebar:
  order: 1
---

:::caution[Ранній попередній перегляд]
Релізи VHSpaces 0.x — це ранні попередні версії: застосунок ще в розробці й поки може вміти небагато.
Стежте за змінами в [журналі змін](https://github.com/VasylHerman/VHSpaces/blob/main/CHANGELOG.md).
:::

Щоб встановити VHSpaces, не потрібні ні Xcode, ні інші інструменти розробника. Потрібна macOS 15
або новіша; підтримуються Mac на Apple Silicon та Intel.

## Через Homebrew

```sh
brew install --cask vasylherman/tap/vhspaces
```

Команда встановлює `VHSpaces.app` у `/Applications` і консольний інструмент `vhspaces`.

## Завантаження

1. Завантажте `VHSpaces-<версія>.zip` з
   [останнього релізу](https://github.com/VasylHerman/VHSpaces/releases/latest).
2. Розпакуйте архів і перетягніть **VHSpaces** у **Програми**.

## Перший запуск: «Apple не може перевірити VHSpaces»

VHSpaces ще не нотаризований Apple, тож macOS блокує перший запуск. Щоб дозволити його:

1. Відкрийте VHSpaces один раз і закрийте попередження.
2. Відкрийте Системні параметри → Приватність і безпека, прокрутіть униз і натисніть
   **Усе одно відкрити** біля повідомлення про VHSpaces, потім підтвердьте.

Або в Терміналі:

```sh
xattr -dr com.apple.quarantine /Applications/VHSpaces.app
```

## Перед першим запуском

- **Закрийте інші віконні менеджери.** Два тайлові менеджери боротимуться за ті самі вікна.
- **Вимкніть Stage Manager:** Системні параметри → Робочий стіл і Dock → Stage Manager.

## Дозвіл Accessibility

VHSpaces переміщує й змінює розмір вікон через macOS Accessibility API, тому йому потрібен дозвіл
**Accessibility** (Універсальний доступ). Під час першого запуску VHSpaces просить macOS показати
діалог дозволу. Натисніть **Відкрити Системні параметри** й увімкніть **VHSpaces** у Приватність і
безпека → Універсальний доступ. Якщо його немає в списку, натисніть **+** і додайте `VHSpaces.app`
з Програм.

Без цього дозволу VHSpaces не чіпає жодного вікна.

## Оновлення й видалення

- Homebrew: `brew upgrade --cask vhspaces`, `brew uninstall --cask vhspaces`
- Ручне встановлення: див. [Видалення](../../troubleshooting/#видалення).
