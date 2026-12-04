<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/wordmark.png">
    <img src="docs/wordmark-dark.png" alt="AI Duo" width="300">
  </picture>
</p>

<p align="center"><img src="docs/AppIcon-1024.png" alt="AI Duo icon" width="128"></p>

<p align="center"><b>Claude і ChatGPT поруч</b> · Claude and ChatGPT, side by side</p>

<p align="center"><img src="docs/touchbar-en.gif" alt="AI Duo on the Touch Bar: Claude and ChatGPT working, asking for you, done" width="720"></p>

## What it is

Two tiny pixel heroes live on your Mac: one is **Claude**, the other is **ChatGPT**.
Each one shows how its tasks are going: working, waiting for you, or done.

When one of them needs you (a question, a permission), it pings you and grabs your attention.
So you don't have to sit in the chat and watch what's happening. Do your own thing, even watch
a movie: they'll let you know when you're needed and when the work is done.

They live on the Touch Bar, under the notch or in the menu bar next to the clock.
The app speaks English or Ukrainian, following your Mac.

<p align="center"><img src="docs/menubar-en.png" alt="The two heroes in the menu bar next to the clock" width="420">
&nbsp;&nbsp;<img src="docs/menu-en.png" alt="The AI Duo menu" width="300"></p>

AI Duo is an independent fan project. It is **not affiliated with, endorsed by or sponsored
by Anthropic or OpenAI**. "Claude" and "ChatGPT" are trademarks of their owners and are used here
only to say which app each hero is watching.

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
| спокій | нічого не відбувається, показується мем дня |
| працює | Claude будує вежу по цеглинці, кухар ChatGPT мішає в казанку, поруч видно, що саме робиться і скільки часу |
| чекає на тебе | питання чи дозвіл: Claude знизує плечима з «?», кухар підкидає паличку з «?» |
| готово | Claude танцює й ставить прапорець, кухар знімає кришку з таці з варениками |

Натиснеш на персонажа, і відкриється його застосунок. Затиснеш, і з'являться деталі.

<p align="center"><img src="docs/menubar-uk.png" alt="Герої в рядку меню біля годинника" width="420">
&nbsp;&nbsp;<img src="docs/menu-uk.png" alt="Меню AI Duo" width="300"></p>

### Де живуть персонажі

Програма обирає сама, а в меню AI Duo → «Де показувати» можна змінити:

1. **Touch Bar** (MacBook Pro 2016-2022);
2. **під чубчиком** (MacBook з виїмкою під камеру): маленька бирка одразу під виїмкою, рядок меню лишається вільним;
   текст випадає вниз лише при наведенні мишки;
3. **у рядку меню** біля годинника, на будь-якому Mac;

## Встановлення

Потрібна macOS 11 або новіша.

**Найпростіше: завантажити.** На сторінці [Releases](https://github.com/vibevicky-hub/ai-duo/releases/latest)
завантаж `AI-Duo-….dmg`, відкрий і перетягни AI Duo у «Програми».
Перший запуск: macOS напише, що не може перевірити програму (AI Duo незалежний проєкт, і Apple його
не перевіряла). Тоді «Системні параметри» → «Конфіденційність і безпека» → «Усе одно відкрити». Один раз.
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
  Після твого «так» кухар тримає «?» доти, доки дозволена команда не закінчиться: саму мить, коли ти
  відповідаєш, Codex нікуди не записує.
- **«Стежити за звичайними чатами Claude і ChatGPT…»**: для звичайних чатів в обох застосунках.
  Потрібен дозвіл «Доступність» (Конфіденційність і безпека → Доступність): програма шукає біля поля для повідомлення
  кнопку «Зупинити», яка видна, поки пишеться відповідь. Текст чатів вона не читає.
  Вікно можна ховати за іншими, але не згортати в Dock: зі згорнутого вікна macOS нічого не показує.

AI Duo нічого не надсилає в інтернет і не відкриває жодних мережевих портів.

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

## Фрази й меми

Фрази персонажів і меми вбудовані в програму, змінити їх у налаштуваннях не можна.
Вони лежать у `Resources/texts.txt` (українською) і `Resources/texts-en.txt` (англійською):

- `[idle]`: меми (мем дня, один на весь день);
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
