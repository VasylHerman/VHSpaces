---
title: Налаштування
description: Файл налаштувань vhspaces.toml.
sidebar:
  order: 3
---

VHSpaces працює й без файлу налаштувань. Щоб змінити налаштування, створіть
`~/.config/vhspaces/vhspaces.toml` — файл у форматі [TOML](https://toml.io). Усі параметри
перелічено в [довіднику параметрів](../../reference/config/).

Файл має формат налаштувань, поширений серед віконних менеджерів macOS із розкладанням вікон.
Якщо у вас уже є такий файл, не пишіть новий, а зробіть посилання на нього, і все, що підтримує
VHSpaces, працюватиме як раніше:

```sh
mkdir -p ~/.config/vhspaces
ln -s ~/path/to/your/existing-config.toml ~/.config/vhspaces/vhspaces.toml
```

Параметри й команди, яких VHSpaces ще не підтримує, він читає й пропускає, без помилки: меню
перелічує їх у пункті **Config: N not supported yet, ignored**, і так само `vhspaces
reload-config`.

Файл налаштувань замінює типові: працюють лише клавіші, призначені в ньому, а відступи дорівнюють
0, якщо він їх не задає. Без файлу VHSpaces використовує свої [типові
клавіші](../../reference/keybindings/).

## Перечитування

VHSpaces помічає, коли ви зберігаєте файл, і застосовує його протягом секунди. Також можна
вибрати **Reload Config** у меню або виконати `vhspaces reload-config`.

Якщо у файлі є помилка, VHSpaces залишає попередні налаштування й пише, що не так і в якому
рядку: у меню, у відповіді `vhspaces reload-config` і в `vhspaces debug-state` у полі
`config.error`. Наприклад:

```text
$ vhspaces reload-config
vhspaces: ~/.config/vhspaces/vhspaces.toml: line 3: `gaps.outer.left` must be from 0 to 200, not 500; keeping the previous settings
```

## Робочі простори

`persistent-workspaces` перелічує робочі простори, які існують завжди, навіть порожні, у тому
порядку, в якому їх показує меню. Будь-який інший простір існує, поки в ньому є вікна або він на
дисплеї.

```toml
config-version = 2
persistent-workspaces = ["1", "2", "3", "S"]
```

Без `config-version = 2` замість цього завжди існують простори, які називають ваші клавіші
(`workspace S`, `move-node-to-workspace S`).

## Відступи

Відстань між вікнами та між вікнами й краями екрана, у пунктах:

```toml
[gaps]
inner.horizontal = 12   # між вікнами поруч
inner.vertical = 12     # між вікнами одне над одним
outer.left = 8
outer.bottom = 8
outer.top = 8
outer.right = 8
```

Відступ може відрізнятися для дисплеїв. Спершу перелічіть дисплеї, тоді значення для решти:

```toml
[gaps]
outer.top = [{ monitor.main = 16 }, { monitor.'DELL' = 8 }, 24]
inner.horizontal = [{ monitor.secondary = 4 }, 12]
```

Дисплей — це `main`, `secondary` (перший інший дисплей зліва направо), номер (зліва направо, від
1) або шаблон, що є в його назві, як-от `'DELL'`. Для кожного відступу діє перший запис, який
називає дисплей.

## Клавіші

`[mode.main.binding]` перелічує всі клавіші й [команди](../../reference/commands/), які вони
виконують. Аварійна клавіша `ctrl-alt-cmd-esc` діє завжди, і її не можна змінити.

```toml
[mode.main.binding]
alt-h = 'focus left'
alt-shift-h = 'move left'
alt-enter = 'layout tiles horizontal vertical'
alt-1 = 'workspace 1'
alt-shift-1 = 'move-node-to-workspace 1'
ctrl-alt-left = 'focus left'      # стрілки теж працюють
```

Клавіші записують як модифікатори й клавішу через `-`: модифікатори — `ctrl`, `alt` (Option),
`shift` і `cmd`; клавіші — літери, цифри, назви на зразок `slash`, `space`, `enter`, `esc`,
`left` і `f1`–`f12`.

Клавіша може виконувати кілька команд по черзі: `alt-r = ['reload-config', 'balance']`.

Назви клавіш означають клавіші американської (QWERTY) клавіатури, хоч яку розкладку вибрано:
`alt-h` — це клавіша, де на QWERTY стоїть H. Для іншої розкладки вкажіть її в `key-mapping`, і
назви відповідатимуть їй:

```toml
key-mapping.preset = 'dvorak'      # або 'colemak'; типово 'qwerty'

# Або назвіть клавіші самі, за американською клавішею на тому ж місці; клавіші з іншими літерами — в лапках
[key-mapping.key-notation-to-key-code]
"й" = 'q'
"ц" = 'w'

[mode.main.binding]
"alt-й" = 'workspace 1'
```

### Режими клавіш

Режим — це другий набір клавіш для команд, потрібних час від часу. `mode <name>` замінює основні
клавіші клавішами з `[mode.<name>.binding]`, а `mode main` повертає основні. Поки режим увімкнено,
рядок меню показує його назву, наприклад `1 │ 2  [service]`. Клавіші режиму можуть бути без
модифікатора, бо їх перехоплено лише на цей час:

```toml
[mode.main.binding]
alt-shift-semicolon = 'mode service'

[mode.service.binding]
esc = ['reload-config', 'mode main']
r = ['flatten-workspace-tree', 'mode main']          # скинути розкладку
f = ['layout floating tiling', 'mode main']          # вікно плаває або в розкладці
backspace = ['close-all-windows-but-current', 'mode main']
alt-shift-h = ['join-with left', 'mode main']        # поставити під вікном ліворуч
```

Перечитування налаштувань повертає режим `main`. `on-mode-changed` виконує команди під час кожного перемикання,
наприклад щоб показати режим у рядку стану (див. [Запуск програм](#запуск-програм)).

## Правила для програм

Правило `[[on-window-detected]]` діє на нові вікна однієї програми, яку знаходять за
ідентифікатором. `run` або надсилає їх у робочий простір, або робить плаваючими. Ідентифікатор
програми можна дізнатися через `vhspaces list-windows` (`app.bundleID`) або
`osascript -e 'id of app "Music"'`.

```toml
# Ніколи не розкладати Системні параметри
[[on-window-detected]]
if.app-id = 'com.apple.systempreferences'
run = 'layout floating'

# Музика завжди відкривається в просторі 9 (без перемикання на нього)
[[on-window-detected]]
if.app-id = 'com.apple.Music'
run = 'move-node-to-workspace 9'
```

Окрім `if.app-id`, правило може перевіряти назву програми чи заголовок вікна регулярним виразом
(збіг будь-де, без огляду на регістр) і простір, у якому вікно відкривається. Мають справджуватися
всі умови правила:

```toml
# Вікна всіх месенджерів ідуть у простір C
[[on-window-detected]]
if.app-name-regex-substring = 'slack|telegram|whatsapp'
run = 'move-node-to-workspace C'

# «Картинка в картинці» плаває
[[on-window-detected]]
if.window-title-regex-substring = '^picture.in.picture$'
run = 'layout floating'
```

Діє перше правило, що підходить. Якщо в ньому є `check-further-callbacks = true`, діють і наступні
правила, що підходять: будь-яке з них може зробити вікно плаваючим, а простір бере останнє.

Правило діє, коли VHSpaces уперше бачить вікно. Щоб повернути вже відкриті вікна туди, куди
кажуть правила, виконайте `vhspaces run-callback --for-every-window on-window-detected` або
призначте це клавіші:

```toml
[mode.main.binding]
ctrl-alt-r = 'run-callback --for-every-window on-window-detected'
```

## Запуск програм

VHSpaces може запускати програми й команди, коли щось стається, наприклад щоб рядок стану на
кшталт SketchyBar показував актуальні простори:

```toml
# Один раз, коли VHSpaces починає керувати вікнами
after-startup-command = ['exec-and-forget sketchybar']

# Один раз перед ними, лише коли VHSpaces запускається під час входу в систему
after-login-command = ['exec-and-forget open -a Mail']

# Під час кожної зміни простору, з новим і попереднім простором у змінних середовища
exec-on-workspace-change = ['/bin/bash', '-c',
    'sketchybar --trigger workspace_change FOCUSED=$VHSPACES_FOCUSED_WORKSPACE PREV=$VHSPACES_PREV_WORKSPACE']

# Щоразу, коли фокус переходить до іншого вікна
on-focus-changed = ['move-mouse window-lazy-center']

# Щоразу, коли команда `mode` перемикає режим клавіш
on-mode-changed = ['exec-and-forget sketchybar --trigger mode_change MODE=$VHSPACES_MODE']
```

- `after-login-command`, `after-startup-command`, `on-focus-changed` і `on-mode-changed` приймають
  [команди](../../reference/commands/); `exec-and-forget <shell command>` запускає команду через
  `/bin/bash -c` і не чекає на неї, з режимом клавіш у `VHSPACES_MODE`.
- `exec-on-workspace-change` — програма та її аргументи, що запускаються напряму (для оболонки
  використайте `/bin/bash -c`). `VHSPACES_FOCUSED_WORKSPACE` і `VHSPACES_PREV_WORKSPACE` містять
  простори; скриптам, написаним для іншого віконного менеджера, потрібні саме ці назви. Програму,
  що працює довше 10 секунд, буде зупинено.
- Програми запускаються після зміни й ніколи не затримують VHSpaces; теки Homebrew є в їхньому
  `PATH`. Їхній вивід відкидається.

### Запити від рядка стану

Рядок стану чи скрипт дізнається в VHSpaces, що є, через
[команди](../../reference/commands/)-запити, які виводять по рядку на кожен елемент:

```sh
vhspaces list-workspaces --all                  # 1 … 9 та інші простори з вікнами
vhspaces list-workspaces --monitor focused --empty no
vhspaces list-windows --workspace focused --format '%{app-name}: %{window-title}'
vhspaces list-windows --focused --json          # усі поля в JSON
vhspaces list-monitors                          # 1 | LG HDR 4K, нумерація зліва направо
```

- `list-windows` приймає `--all`, `--focused` або `--workspace <name|focused|visible>`;
  `list-workspaces` — `--all`, `--focused` або `--monitor <focused|all|N>`, а також
  `--empty yes|no` і `--visible yes|no`.
- Поля для `--format`: `%{window-id}`, `%{window-title}`, `%{app-name}`, `%{app-bundle-id}`,
  `%{app-pid}`, `%{workspace}`, `%{workspace-is-focused}`, `%{workspace-is-visible}`,
  `%{monitor-id}`, `%{monitor-name}` і `%{monitor-is-main}`, кожне там, де воно має сенс.
- Простір, якого не видно, належить дисплею, на якому він з'явиться: тому, до якого його
  прив'язано, або тому, де його показували востаннє.
- Скрипти, написані для іншого віконного менеджера, працюють, щойно викликають `vhspaces` і
  читають змінні `VHSPACES_*`, описані вище.

### Стеження за змінами

`vhspaces subscribe` лишається запущеним і виводить по рядку JSON на кожну подію, тож рядок стану
стежить за VHSpaces через одне з'єднання, а не запускає програму на кожну зміну. Перші рядки дають
поточний стан, тож рядок стану одразу показує правильне.

```sh
vhspaces subscribe all     # або деякі з: workspace-changed focus-changed mode-changed
```

```json
{"event":"workspace-changed","previous-workspace":"1","workspace":"2"}
{"app-bundle-id":"com.apple.Safari","app-name":"Safari","event":"focus-changed","window-id":42,"window-title":"Start Page","workspace":"2"}
{"event":"mode-changed","mode":"service"}
```

- `focus-changed` приходить раз на швидку низку змін фокуса, з останнім вікном; коли жодне вікно
  не у фокусі, поля вікна — `null`.
- Команда завершується, коли VHSpaces виходить, з кодом `69`: рядок стану, що запускає її в
  циклі, підхопить VHSpaces знову після перезапуску.

## Спробувати VHSpaces лише на кількох програмах

Поки ви пробуєте VHSpaces, можна дозволити йому керувати лише кількома програмами або обчислювати
розкладку, нічого не рухаючи. Це параметри застосунку, а не файлу налаштувань:

```sh
open ~/Applications/VHSpaces.app --args --allow com.apple.TextEdit --dry-run
```
