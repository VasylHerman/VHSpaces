---
title: Встановлення
description: Зберіть VHSpaces з вихідного коду й надайте йому дозвіл Accessibility.
---

:::caution[Релізу ще немає]
Готового до завантаження релізу VHSpaces поки немає. Наразі його збирають з вихідного коду.
:::

## Вимоги

- macOS 15 або новіша
- Command Line Tools (`xcode-select --install`) або Xcode зі Swift 6.2 чи новішим
- [mise](https://mise.jdx.dev) для запуску задач проєкту

## Збірка з вихідного коду

```sh
git clone https://github.com/VasylHerman/VHSpaces.git
cd VHSpaces
mise run check    # зібрати й запустити тести
```

## Перед першим запуском

- **Закрийте інші віконні менеджери.** Два тайлові менеджери боротимуться за ті самі вікна.
- **Вимкніть Stage Manager:** Системні параметри → Робочий стіл і Dock → Stage Manager.

## Дозвіл Accessibility

VHSpaces переміщує й змінює розмір вікон через macOS Accessibility API, тому йому потрібен дозвіл
**Accessibility** (Універсальний доступ): Системні параметри → Приватність і безпека → Універсальний доступ.
Увімкніть **VHSpaces** у списку.

Без цього дозволу VHSpaces не чіпає жодного вікна й повідомляє про це в меню в рядку меню.
