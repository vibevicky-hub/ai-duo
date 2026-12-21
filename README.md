<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/wordmark.png">
    <img src="docs/wordmark-dark.png" alt="AI Duo" width="300">
  </picture>
</p>

<p align="center"><img src="docs/AppIcon-1024.png" alt="AI Duo icon" width="128"></p>

<p align="center"><b>Claude і ChatGPT поруч</b> · Claude and ChatGPT, side by side</p>

<p align="center"><a href="#what-it-is">English</a> · <a href="#що-це">Українською</a></p>

<p align="center"><img src="docs/touchbar-en.gif" alt="AI Duo on the Touch Bar: Claude and ChatGPT working, asking for you, done" width="720"></p>

## What it is

Two tiny pixel heroes live on your Mac: one is **Claude**, the other is **ChatGPT**.
Each one shows how its tasks are going: working, waiting for you, or done.

When one of them needs you (a question, a permission), it pings you and grabs your attention.
So you don't have to sit in the chat and watch what's happening. Do your own thing, even watch
a movie: they'll let you know when you're needed and when the work is done.

- **Claude** (chats in the Claude app, its Code tab and Claude Code in Terminal): an orange pixel builder;
- **ChatGPT** (the ChatGPT app and its Codex tasks): a blue chef in a toque ("let him cook").

What they show:

| State | What's going on |
|---|---|
| resting | nothing is going on, the phrase of the day is shown |
| working | Claude builds a tower brick by brick, the ChatGPT chef stirs his pot; next to them you see what exactly is being done and for how long |
| waiting for you | a question or a permission: Claude shrugs with a "?", the chef tosses a stick with a "?" |
| done | Claude dances and plants a flag, the chef lifts the lid off his pot and there's a roast turkey inside |

Click a hero to open its app. Press and hold for details.

<p align="center"><img src="docs/menubar-en.png" alt="The two heroes in the menu bar next to the clock" width="420">
&nbsp;&nbsp;<img src="docs/menu-en.png" alt="The AI Duo menu" width="300"></p>

AI Duo is an independent fan project. It is **not affiliated with, endorsed by or sponsored
by Anthropic or OpenAI**. "Claude" and "ChatGPT" are trademarks of their owners and are used here
only to say which app each hero is watching.

### Where the heroes live

The app picks the place itself; you can change it in the AI Duo menu → "Where to show":

1. **Touch Bar** (MacBook Pro 2016-2022);
2. **around the notch** (MacBooks with a camera notch): small pets on both sides of the notch, like the iPhone's Dynamic Island;
   when menus or icons reach the notch, the pets move into a small tag right below it, so nothing gets covered;
   the text drops down only when you hover over it;
3. **in the menu bar** next to the clock, on any Mac.

## Installation

Requires macOS 11 or later.

**Easiest: download.** On the [Releases](https://github.com/vibevicky-hub/ai-duo/releases/latest) page
download `AI-Duo-….dmg`, open it and drag AI Duo into Applications.
First launch: macOS will say it can't verify the app (AI Duo is an independent project and Apple
hasn't checked it). Then go to System Settings → Privacy & Security → "Open Anyway". Only once.
This file is built for Macs with Apple silicon (M1 and later). On an Intel Mac, install with Homebrew.

**With Homebrew (no such warning):**

```bash
brew install vibevicky-hub/tap/ai-duo
```

```bash
ai-duo
```

Homebrew builds the app right on your Mac (about a minute), so macOS doesn't block it.

If a new Terminal window can't find the command (`command not found: ai-duo`), Homebrew itself
isn't in the list of places where Terminal looks for commands. Homebrew asks you to add it at the end
of its installation, and that step is easy to miss. On a Mac with Apple silicon one line fixes it
(open a new Terminal window afterwards); an Intel Mac doesn't need it:

```bash
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
```

**First launch.** AI Duo asks for everything it needs in one window: connect Claude, connect
Codex (if it's on this Mac), the Accessibility permission for regular chats, and opening at login.
Untick what you don't need.
macOS lets you turn on Accessibility only by hand, so the app opens the right settings page,
where you switch AI Duo on.

**To have AI Duo start by itself after a restart:** AI Duo menu → **"Open at login"**
(if you didn't do it at first launch). Then you no longer need the Terminal command.
You can turn it off there too, or in System Settings → General → Login Items.

**Updates.** Every few hours AI Duo checks GitHub for a new version. When there is one, a small blue
arrow appears next to the AI Duo icon in the menu bar, and the menu starts with **"Update AI Duo to …"**.
One click: AI Duo downloads the new version, checks that it really comes from here and is signed
the same way as yours, and restarts. Your settings and connections stay.
If you installed it with Homebrew, the same button runs the Homebrew update for you (Homebrew builds
the new version, a few minutes). To check right away: **"Check for updates"** in the menu.
This works from version 0.2.9 on. To get there from 0.2.8 or older, update once the usual way
(download the new `.dmg`, or `brew upgrade ai-duo`).

**Build it yourself** (needs the Xcode Command Line Tools: `xcode-select --install`):

```bash
./build.sh && open "build/AI Duo.app"
```

### Connections

AI Duo lives in the menu bar (an icon with two little heads). At first launch it offers everything
below in one window. Later you can change it in its menu → **"Connections"**:

- **"Connect Claude…"**: for Claude Code (the Code tab in the Claude app, and Terminal).
  Adds a small script to `~/.claude/settings.json` (a copy is kept next to it as
  `settings.json.touchpets-backup`). Open Claude Code sessions need a restart.
- **ChatGPT**: Codex tasks in the ChatGPT app (the new one, built on Codex) are written to the log `~/.codex/sessions`.
  The app sees them by itself, with no permissions (it reads only event names, never the conversation text).
  Regular ChatGPT chats don't go into this log: for them you need the last item.
- **"Connect Codex…"**: so the chef shows when Codex has stopped and is waiting for your permission
  (Codex doesn't write that to its log, so without this the chef shows "working" at such moments).
  Adds a small script to `~/.codex/hooks.json` (a copy is kept next to it as `hooks.json.touchpets-backup`).
  The script passes on only which conversation is waiting. It doesn't read what Codex wants to run.
  Codex runs a new script only after you approve it. In the ChatGPT app open the menu
  ChatGPT → Settings… → Coding → Hooks, click the "User config" row and then "Trust" next to the hook
  (if you expand it, the "Command" field shows `codex-hook.sh`).
  If the page says "No hooks found": ChatGPT shows hooks only when at least one folder is open in it,
  so choose File → Open Folder…, pick any folder (a new empty one is fine; ChatGPT may ask whether
  to trust it) and open the Hooks page again. Codex in Terminal asks about it by itself when it starts.
  Until this is done, the AI Duo menu says "Codex: approve it in ChatGPT…".
  On the same page there is a switch to the right of the hook. If it is off, Codex doesn't run the script,
  even an approved one; then the AI Duo menu says "Codex: switched off in ChatGPT…" and tells you how to turn it on.
  The chef shows "?" only when you are the one being asked: in ChatGPT that's the "Ask for approval" mode
  (the button under the message box). In the "Approve for me" mode ChatGPT doesn't ask you: its automatic
  reviewer checks the actions, so the chef shows "working" all that time.
  After your "yes" the chef keeps the "?" until the approved command finishes: Codex doesn't record
  the moment you answer anywhere.
- **"Watch regular Claude and ChatGPT chats…"**: for regular chats in both apps.
  Needs the Accessibility permission (Privacy & Security → Accessibility): next to the message box the app looks
  for the Stop button, which is visible while an answer is being written. It doesn't read the chats.
  When a Claude chat isn't on screen, Claude's list of chats tells when it has finished (the blue dot of
  an unread answer); the names of chats are only compared there, never kept.
  The window can be hidden behind others, but not minimized to the Dock: macOS shows nothing from a minimized window.

AI Duo sends nothing about you to the internet and opens no network ports. The only thing it asks
online is which version of AI Duo on GitHub is the newest.

### If a hero shows the wrong thing

The folder `~/Library/Application Support/TouchPets` has three small files with no conversation text:

- `timeline.txt`: a diary of what changed and when (for example, "working → done");
- `chatgpt-debug.txt` and `claude-debug.txt`: what the app sees right now.

You can attach them to a bug report.

### New release (for the author)

```bash
./make-release.sh
```

The script makes `build/AI-Duo-<version>.dmg` and the source archive for Homebrew, and updates the recipe `packaging/ai-duo.rb`.
The version is set in `build.sh` (`CFBundleShortVersionString`).

## Phrases

The phrases of the day and the heroes' phrases are built into the app; they can't be changed in the settings.
They live in `Resources/texts.txt` (Ukrainian) and `Resources/texts-en.txt` (English):

- `[idle]`: phrases of the day (one for the whole day, the next one the next day);
- `[claude_working]`, `[chatgpt_working]`: funny verbs while a hero is working;
- `[claude_permission]`, `[claude_question]`, `[claude_done]`, `[chatgpt_wait]`, `[chatgpt_question]`, `[chatgpt_done]`.

## Language

The app speaks your Mac's language: Ukrainian on a Ukrainian Mac, English on any other.
You can change it in the AI Duo menu → **"Мова · Language"**.

## Sounds

When a hero calls you (a question or a permission) or has finished, a short pixel tune plays:
Claude and ChatGPT each have their own. During videos and calls AI Duo stays quiet.
AI Duo menu → **"Sounds"**: turn each one on or off, or listen to it.

Your own sound: put a WAV with the same name into `~/Library/Application Support/TouchPets/sounds`
(the built-in ones are in `Resources/sounds`).

## Your own characters (skins)

Put PNG frames into the folder `~/Library/Application Support/TouchPets/characters`:

```
<who>_<state>_<number>.png
```

- `who`: `claude` or `chatgpt`;
- `state`: `idle`, `work`, `wait`, `done`;
- frame size **60×60** or wider, up to **90×60** (like the chef), **transparent background**; the bar's background is black.

Your frames replace the built-in ones **state by state**. For example, if you add only
`chatgpt_wait_1.png … chatgpt_wait_4.png`, only "waiting for you" changes.
For Claude, states missing from the folder play the original animation.

Frame durations are set by a `*.json` file in the same folder:

```json
{
  "animations": [
    { "state": "wait", "frames": [
      { "file": "chatgpt_wait_1.png", "duration_ms": 200 },
      { "file": "chatgpt_wait_2.png", "duration_ms": 900 }
    ] }
  ]
}
```

To play the beginning only once and then repeat just part of the animation, add
`"loop_from": "chatgpt_done_9.png"` to the state: after the first play the animation starts over from that frame.
That's how the chef opens his pot once and then just celebrates.

> **Important:** only put drawings you have the rights to into the folder. Other companies' characters
> (for example, from their apps) are fine to keep for yourself, but shouldn't be shared along with the app.

## Drawing tools

- `tools/make-chef.swift`: draws the ChatGPT chef (`chatgpt_*` in `Resources/characters`).
- `tools/make-sounds.swift`: creates the tunes (`Resources/sounds/*.wav`); the notes are written right in the file.
- `tools/make-brick-work.swift`: turns the 4 frames of the "brick joke" into brick-by-brick building
  (`claude_work_*`): one brick per hammer blow, row by row from the bottom up.

How to run each one is written at the top of its file.

## Credits and licenses

- The Claude hero's animation (walking, hammer, "?", dance, flag) is ported from
  [touchbar-claude](https://github.com/nokzon/touchbar-claude) © 2026 Janelle Tan, MIT license:
  `Sources/ClaudeMascot.swift`, `Resources/characters/LICENSE-Claude.txt`.
  The brick tower is drawn based on that animation.
- The ChatGPT chef: an original character of this project.
- AI Duo icons and wordmark: `docs/`, `Resources/brand/` (palette in `docs/palette.md`).
- **AI Duo is released under the MIT license**: see [LICENSE](LICENSE). You can freely use, change and share it as long as you keep this license file.

---

## Що це

На твоєму Mac живуть два малесенькі піксельні герої: **Claude** і **ChatGPT**.
Кожен показує, як ідуть його задачі: працює, чекає на тебе чи вже все готово.

Коли без тебе не обійтися (питання чи дозвіл), герой тебе пінгує й привертає увагу.
Тож не треба весь час сидіти в чаті й дивитися, що там відбувається. Займайся своїми справами,
хоч фільм дивись: вони самі скажуть, коли потрібна твоя відповідь і коли робота готова.

<p align="center"><img src="docs/touchbar-uk.gif" alt="AI Duo на Touch Bar українською" width="720"></p>

- **Claude** (чати в застосунку Claude, вкладка Code і Claude Code в Терміналі): помаранчевий піксельний будівельник;
- **ChatGPT** (застосунок ChatGPT і його задачі Codex): синій кухар у ковпаку («let him cook»).

Що вони показують:

| Стан | Що відбувається |
|---|---|
| спокій | нічого не відбувається, показується фраза дня |
| працює | Claude будує вежу по цеглинці, кухар ChatGPT мішає в казанку, поруч видно, що саме робиться і скільки часу |
| чекає на тебе | питання чи дозвіл: Claude знизує плечима з «?», кухар підкидає паличку з «?» |
| готово | Claude танцює й ставить прапорець, кухар піднімає кришку з казанка, а там запечена індичка |

Натиснеш на персонажа, і відкриється його застосунок. Затиснеш, і з'являться деталі.

<p align="center"><img src="docs/menubar-uk.png" alt="Герої в рядку меню біля годинника" width="420">
&nbsp;&nbsp;<img src="docs/menu-uk.png" alt="Меню AI Duo" width="300"></p>

AI Duo це незалежний фанатський проєкт. Він **не пов'язаний з Anthropic чи OpenAI, ними не схвалений
і не спонсорований**. «Claude» і «ChatGPT» це торгові марки їхніх власників; тут вони вжиті лише для того,
щоб сказати, за яким застосунком стежить кожен герой.

### Де живуть персонажі

Програма обирає сама, а в меню AI Duo → «Де показувати» можна змінити:

1. **Touch Bar** (MacBook Pro 2016-2022);
2. **біля чубчика** (MacBook з виїмкою під камеру): маленькі вихованці з обох боків виїмки, як Dynamic Island на iPhone;
   коли меню чи значки доходять до виїмки, вихованці переходять у маленьку бирку під нею, тож нічого не закривається;
   текст випадає вниз лише при наведенні мишки;
3. **у рядку меню** біля годинника, на будь-якому Mac;

## Встановлення

Потрібна macOS 11 або новіша.

**Найпростіше: завантажити.** На сторінці [Releases](https://github.com/vibevicky-hub/ai-duo/releases/latest)
завантаж `AI-Duo-….dmg`, відкрий і перетягни AI Duo у «Програми».
Перший запуск: macOS напише, що не може перевірити програму (AI Duo незалежний проєкт, і Apple його
не перевіряла). Тоді «Системні параметри» → «Приватність і безпека» → «Все одно відкрити». Один раз.
Цей файл зібрано для Mac з процесором Apple (M1 і новіші). На Mac з Intel став через Homebrew.

**Через Homebrew (без цього попередження):**

```bash
brew install vibevicky-hub/tap/ai-duo
```

```bash
ai-duo
```

Homebrew збирає програму прямо на твоєму Mac (приблизно хвилина), тому macOS її не блокує.

Якщо в новому вікні Термінала команда не знаходиться (`command not found: ai-duo`), значить сам
Homebrew не доданий до списку місць, де термінал шукає команди. Він просить зробити це наприкінці
свого встановлення, і цей крок легко пропустити. На Mac з процесором Apple це виправляє один рядок
(після нього відкрий нове вікно Термінала); на Mac з Intel цього не потрібно:

```bash
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
```

**Перший запуск.** AI Duo одним вікном питає про все, що йому потрібно: підключити Claude, підключити
Codex (якщо він є на цьому Mac), дозвіл «Доступність» для звичайних чатів і запуск разом із Mac.
Зайве можна зняти галочкою.
«Доступність» macOS дозволяє вмикати лише вручну, тому програма відкриє потрібну сторінку
налаштувань, а там треба ввімкнути AI Duo.

**Щоб AI Duo вмикався сам після перезавантаження:** меню AI Duo → **«Запускати разом із Mac»**
(якщо цього не зроблено при першому запуску). Тоді команда в Терміналі більше не потрібна.
Вимкнути можна там само або в «Системні параметри» → «Загальні» → «Елементи входу».

**Оновлення.** Раз на кілька годин AI Duo перевіряє на GitHub, чи вийшла нова версія. Коли вийшла,
біля значка AI Duo в рядку меню з'являється маленька синя стрілка, а меню починається з
**«Оновити AI Duo до …»**. Один клік: AI Duo завантажить нову версію, перевірить, що вона справді
звідси й підписана так само, як твоя, і перезапуститься. Налаштування й підключення залишаться.
Якщо AI Duo встановлено через Homebrew, та сама кнопка сама запустить оновлення в Homebrew (він збере
нову версію, це кілька хвилин). Перевірити одразу можна пунктом **«Перевірити оновлення»** в меню.
Так працює починаючи з версії 0.2.9. Щоб перейти на неї з 0.2.8 чи старішої, онови один раз звичайним
способом (завантаж новий `.dmg` або `brew upgrade ai-duo`).

**Зібрати самостійно** (потрібні Xcode Command Line Tools: `xcode-select --install`):

```bash
./build.sh && open "build/AI Duo.app"
```

### Підключення

AI Duo живе в рядку меню (значок із двома голівками). При першому запуску він сам пропонує все
нижче одним вікном. Пізніше це можна змінити в його меню → **«Підключення»**:

- **«Підключити Claude…»**: для Claude Code (вкладка Code в застосунку Claude і Термінал).
  Додає маленький скрипт у `~/.claude/settings.json` (поруч зберігається копія
  `settings.json.touchpets-backup`). Відкриті сесії Claude Code треба перезапустити.
- **ChatGPT**: задачі Codex у застосунку ChatGPT (новому, на основі Codex) записуються в журнал `~/.codex/sessions`.
  Програма бачить їх сама, без дозволів (читає лише назви подій, без тексту розмов).
  Звичайні чати ChatGPT у цей журнал не потрапляють: для них потрібен останній пункт.
- **«Підключити Codex…»**: щоб кухар показував, коли Codex зупинився й чекає твого дозволу
  (у журнал Codex цього не пише, тож без підключення кухар у такі хвилини показує «працює»).
  Додає маленький скрипт у `~/.codex/hooks.json` (поруч зберігається копія `hooks.json.touchpets-backup`).
  Скрипт передає лише те, яка розмова чекає. Що саме Codex хоче запустити, він не читає.
  Codex запускає новий скрипт тільки після твого підтвердження. У застосунку ChatGPT відкрий меню
  «ChatGPT» → «Налаштування…» → розділ «Програмування» → «Хуки», натисни рядок «Конфігурація користувача»
  і кнопку «Довіряти» біля хука (якщо його розгорнути, у полі «Команда» буде `codex-hook.sh`).
  Якщо на сторінці написано «Хуків не знайдено»: ChatGPT показує хуки, лише коли в ньому відкрито хоч одну
  папку, тож вибери «Файл» → «Відкрити папку…», вкажи будь-яку папку (можна нову порожню; ChatGPT може
  спитати, чи довіряти їй) і зайди на сторінку «Хуки» ще раз. Codex у Терміналі сам спитає про це під час запуску.
  Поки цього не зроблено, у меню AI Duo написано «Codex: лишилося дозволити в ChatGPT…».
  На тій самій сторінці праворуч від хука є перемикач. Якщо його вимкнути, Codex скрипт не запускає,
  навіть дозволений; тоді в меню AI Duo написано «Codex: вимкнено в ChatGPT…», і там же сказано, як увімкнути.
  Кухар показує «?», лише коли питають саме тебе: у ChatGPT це режим «Запитувати схвалення» (кнопка під полем
  для повідомлення). У режимі «Схвалювати за мене» ChatGPT тебе не питає: дії перевіряє його автоматичний
  перевіряльник, тож кухар весь цей час показує «працює».
  Після твого «так» кухар тримає «?» доти, доки дозволена команда не закінчиться: саму мить, коли ти
  відповідаєш, Codex нікуди не записує.
- **«Стежити за звичайними чатами Claude і ChatGPT…»**: для звичайних чатів в обох застосунках.
  Потрібен дозвіл «Доступність» (Приватність і безпека → Доступність): програма шукає біля поля для повідомлення
  кнопку «Зупинити», яка видна, поки пишеться відповідь. Текст чатів вона не читає.
  Коли чат Claude не на екрані, про його кінець скаже список чатів збоку (синя крапка непрочитаної
  відповіді); назви чатів програма там лише порівнює і ніде не зберігає.
  Вікно можна ховати за іншими, але не згортати в Dock: зі згорнутого вікна macOS нічого не показує.

AI Duo нічого не надсилає про тебе в інтернет і не відкриває жодних мережевих портів. Єдине, що він
питає в мережі, це яка версія AI Duo на GitHub найновіша.

### Якщо герой показує не те

У папці `~/Library/Application Support/TouchPets` є три маленькі файли без тексту розмов:

- `timeline.txt`: щоденник, що й коли змінилося (наприклад, «працює → готово»);
- `chatgpt-debug.txt` і `claude-debug.txt`: що програма бачить просто зараз.

Їх можна додати до повідомлення про помилку.

### Новий випуск (для автора)

```bash
./make-release.sh
```

Скрипт робить `build/AI-Duo-<версія>.dmg`, архів коду для Homebrew і оновлює рецепт `packaging/ai-duo.rb`.
Версія задається в `build.sh` (`CFBundleShortVersionString`).

## Фрази

Фрази дня і фрази персонажів вбудовані в програму, змінити їх у налаштуваннях не можна.
Вони лежать у `Resources/texts.txt` (українською) і `Resources/texts-en.txt` (англійською):

- `[idle]`: фрази дня (одна на весь день, наступного дня наступна);
- `[claude_working]`, `[chatgpt_working]`: смішні дієслова, поки персонаж працює;
- `[claude_permission]`, `[claude_question]`, `[claude_done]`, `[chatgpt_wait]`, `[chatgpt_question]`, `[chatgpt_done]`.

## Мова

Програма говорить мовою Mac: українською на українському Mac, англійською на будь-якому іншому.
Змінити можна в меню AI Duo → **«Мова · Language»**.

## Звуки

Коли персонаж кличе (питання чи дозвіл) або закінчив, грає коротка піксельна мелодія:
у Claude і ChatGPT свої. Під час відео й дзвінків AI Duo мовчить.
Меню AI Duo → **«Звуки»**: увімкнути, вимкнути або послухати кожну.

Свій звук: поклади WAV із такою самою назвою в `~/Library/Application Support/TouchPets/sounds`
(вбудовані лежать у `Resources/sounds`).

## Свої персонажі (скіни)

Поклади PNG-кадри в папку `~/Library/Application Support/TouchPets/characters`:

```
<хто>_<стан>_<номер>.png
```

- `хто`: `claude` або `chatgpt`;
- `стан`: `idle`, `work`, `wait`, `done`;
- розмір кадру **60×60** або ширше, до **90×60** (як кухар), **прозорий фон**, фон бару чорний.

Твої кадри замінюють вбудовані **стан за станом**. Наприклад, якщо додаси лише
`chatgpt_wait_1.png … chatgpt_wait_4.png`, зміниться тільки «чекає на тебе».
Для Claude стани, яких немає у папці, грає оригінальна анімація.

Тривалість кадрів задається файлом `*.json` у тій самій папці:

```json
{
  "animations": [
    { "state": "wait", "frames": [
      { "file": "chatgpt_wait_1.png", "duration_ms": 200 },
      { "file": "chatgpt_wait_2.png", "duration_ms": 900 }
    ] }
  ]
}
```

Щоб початок зіграв лише раз, а далі повторювалася тільки частина анімації, додай до стану
`"loop_from": "chatgpt_done_9.png"`: після першого показу анімація починатиметься з цього кадру.
Так кухар відкриває казанок один раз, а потім лише радіє.

> **Важливо:** клади в папку лише малюнки, на які маєш право. Персонажі інших компаній
> (наприклад, з їхніх застосунків) можна тримати в себе, але не варто поширювати разом із програмою.

## Інструменти для малюнків

- `tools/make-chef.swift`: малює кухаря ChatGPT (`chatgpt_*` у `Resources/characters`).
- `tools/make-sounds.swift`: створює мелодії (`Resources/sounds/*.wav`), ноти записані прямо у файлі.
- `tools/make-brick-work.swift`: з 4 кадрів «цегляного жарту» робить будівництво по цеглинці
  (`claude_work_*`): одна цеглинка на удар молотка, ряд за рядом знизу догори.

Як запускати, написано на початку кожного файлу.

## Подяки та ліцензії

- Анімація персонажа Claude (ходьба, молоток, «?», танець, прапорець) перенесена з
  [touchbar-claude](https://github.com/nokzon/touchbar-claude) © 2026 Janelle Tan, ліцензія MIT:
  `Sources/ClaudeMascot.swift`, `Resources/characters/LICENSE-Claude.txt`.
  Цегляна вежа намальована на основі цієї анімації.
- Кухар ChatGPT: оригінальний персонаж цього проєкту.
- Іконки й напис AI Duo: `docs/`, `Resources/brand/` (палітра в `docs/palette.md`).
- **AI Duo поширюється за ліцензією MIT**: див. [LICENSE](LICENSE). Можна вільно користуватися, змінювати й поширювати, якщо зберігати цей файл ліцензії.
