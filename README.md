<div align="center">
  <img src="tomass_logo.png" alt="Tomass Logo" width="140" />
  <h1>Tomass</h1>
  <p>
    <strong>Молниеносное распознавание текста с экрана (OCR) и перевод для macOS</strong><br/>
    <em>Fast, private on-screen text recognition (OCR) and instant translation for macOS</em>
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?style=flat-square&logo=apple" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-Native%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift" />
    <img src="https://img.shields.io/badge/Vision-OCR-0A84FF?style=flat-square" alt="Vision OCR" />
    <img src="https://img.shields.io/badge/Version-3.8.0-2EA043?style=flat-square" alt="Version 3.8.0" />
  </p>

  <p>
    <a href="#-tomass-ru">🇷🇺 Русский</a> ·
    <a href="#-tomass-en">🇬🇧 English</a>
  </p>
</div>

---

<a name="-tomass-ru"></a>
## 🇷🇺 Tomass (Русский)

**Tomass** — лёгкое menubar-приложение для macOS (аналог TextSniper): выделяете любую область на экране — и распознанный текст мгновенно попадает в буфер обмена или переводится во всплывающем окне прямо у курсора.

### Что умеет
- **Копирование текста с экрана (`⇧⌘2`):** выделяете область — все строки аккуратно склеиваются пробелами и сразу попадают в буфер обмена.
- **Копирование с сохранением переносов (`⇧⌥S`):** сохраняет структуру абзацев, таблиц и списков.
- **Мгновенный перевод (`⇧⌥T`):** распознаёт текст и показывает перевод в плавающем окне рядом с курсором (буфер обмена не перезаписывается).
  - Поддержка **Apple Translation** (офлайн, встроен в macOS 26+) и **Google Translate** (онлайн, работает с macOS 14+).
  - Смена целевого языка «на лету» прямо в окне перевода и кнопка **Copy**.
- **Настраиваемые горячие клавиши:** все три комбинации можно переназначить в **Settings**; дубликаты запрещены.
- **Работает в фоне:** живёт в строке меню (<img src="kitten_menubar.png" alt="Menubar icon" height="16" />), поддерживает автозапуск при входе в систему (`Launch at Login`).

### Ключевые идеи и архитектура
- **Современный стек macOS:**
  - `ScreenCaptureKit` (`SCScreenshotManager`) вместо устаревшего `CGWindowListCreateImage` — стабильный захват на актуальных версиях macOS, корректный подбор масштаба на нескольких мониторах по `CGDirectDisplayID`.
  - `Vision` (`VNRecognizeTextRequest`, режим `.accurate`) для кириллицы, латиницы и других языков.
  - Глобальные хоткеи через `Carbon` (`RegisterEventHotKey`) — не требуют прав *Accessibility*.
- **Быстрый холодный старт и надёжность OCR:**
  - Выполнение на `MLComputeDevice.cpu` по умолчанию убирает ~60-секундную компиляцию моделей ANE при первом запуске (холодный старт ~0.26 с).
  - Каскад автоматических фолбэков против системной ошибки `CRImageReaderError`: нормализация в `sRGB` без альфа-канала, паддинг мелких выделений (минимум 64×64 px), переключение CPU/ANE, `.fast` и PNG re-encode.
  - Умная обрезка (`smartCropRect`) для повышения точности на разреженных областях.
- **Приватность по умолчанию:**
  - Распознанный текст не сохраняется на диск и никуда не отправляется (исключение — явный выбор движка Google при переводе).
  - Приложение не ведёт текстовых логов пользовательских данных.

### Установка

#### Вариант 1: из готового `.dmg` (рекомендуется)
1. Скачайте `Tomass-3.8.dmg` со страницы [**Releases**](../../releases).
2. Откройте `.dmg` и перетащите `Tomass.app` в папку **Applications** (`/Applications`).
3. Запустите **Tomass** — в строке меню появится иконка кота.
4. Выдайте разрешение **Запись экрана** (*System Settings → Privacy & Security → Screen Recording*) — приложение само определит выдачу и уведомит о готовности.

#### Вариант 2: сборка из исходников
Требуется Xcode / Command Line Tools (macOS 14+):
```bash
git clone https://github.com/alexratbor/Tomass.git
cd Tomass
./build.sh 3.8        # соберёт Versions/Tomass-3.8.app
./dmg.sh 3.8          # (опционально) соберёт Versions/Tomass-3.8.dmg
```

### Горячие клавиши (по умолчанию)
| Комбинация | Действие |
|---|---|
| `⇧⌘2` | Распознать текст → скопировать одной строкой |
| `⇧⌥S` | Распознать текст → скопировать с переносами строк |
| `⇧⌥T` | Распознать текст → перевести в окне у курсора |
| `Esc` | Отменить выделение / закрыть окно перевода |

---

<a name="-tomass-en"></a>
## 🇬🇧 Tomass (English)

**Tomass** is a lightweight macOS menubar utility (inspired by TextSniper): drag to select any area on your screen, and the recognized text is immediately copied to your clipboard or translated in a floating popup near your cursor.

### Features
- **Capture & Copy (`⇧⌘2`):** select any region — lines are cleanly joined with spaces and copied to the clipboard.
- **Keep Line Breaks (`⇧⌥S`):** preserves paragraphs, lists, and multi-line formatting.
- **Capture & Translate (`⇧⌥T`):** performs OCR and opens a floating translation popup near the cursor without touching your clipboard.
  - Supports **Apple Translation** (offline, macOS 26+) and **Google Translate** (online, macOS 14+).
  - Switch target languages on the fly and copy results with the **Copy** button.
- **Customizable Shortcuts:** rebind all three hotkeys in **Settings** with built-in duplicate prevention.
- **Menubar-only (`LSUIElement`):** unobtrusive cat icon in the menu bar with optional **Launch at Login**.

### Key Ideas & Architecture
- **Modern macOS Stack:**
  - `ScreenCaptureKit` (`SCScreenshotManager`) instead of deprecated `CGWindowListCreateImage`, with per-display scale detection via `CGDirectDisplayID`.
  - `Vision` (`VNRecognizeTextRequest`, `.accurate`) for multi-language OCR (Cyrillic, Latin, and more).
  - Global hotkeys via `Carbon` (`RegisterEventHotKey`) — zero Accessibility permissions required.
- **Fast Cold Start & Resilient OCR:**
  - Defaults to `MLComputeDevice.cpu`, eliminating the ~60s first-launch ANE model compilation freeze (~0.26s cold start).
  - Multi-tier fallback cascade against `CRImageReaderError`: opaque `sRGB` normalization, small-region padding (min 64×64 px), CPU/ANE switching, `.fast` fallback, and PNG re-encode.
  - Smart second-pass cropping (`smartCropRect`) when text occupies a smaller portion of the selection.
- **Privacy First:**
  - Recognized text is never written to disk and never leaves your Mac (unless you explicitly use the Google Translate engine).

### Installation

#### Option 1: Prebuilt `.dmg` (Recommended)
1. Download `Tomass-3.8.dmg` from [**Releases**](../../releases).
2. Open the `.dmg` and drag `Tomass.app` into **Applications** (`/Applications`).
3. Launch **Tomass** from Applications.
4. Grant **Screen Recording** permission (*System Settings → Privacy & Security → Screen Recording*) — Tomass detects it automatically.

#### Option 2: Build from Source
Requires Xcode / Command Line Tools (macOS 14+):
```bash
git clone https://github.com/alexratbor/Tomass.git
cd Tomass
./build.sh 3.8        # builds Versions/Tomass-3.8.app
./dmg.sh 3.8          # (optional) packages Versions/Tomass-3.8.dmg
```

### Default Hotkeys
| Shortcut | Action |
|---|---|
| `⇧⌘2` | Capture text → copy as a single line |
| `⇧⌥S` | Capture text → copy keeping line breaks |
| `⇧⌥T` | Capture text → translate near cursor |
| `Esc` | Cancel selection / close translation popup |
