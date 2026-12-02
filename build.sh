#!/bin/bash
# Сборка нативного .app бандла Tomass (menubar + ScreenCaptureKit + Vision OCR).
set -euo pipefail
cd "$(dirname "$0")"

# Версию можно передать аргументом: ./build.sh 1.5
VERSION="${1:-}"
if [ -z "$VERSION" ]; then
    # Авто-версия по дате/времени сборки, чтобы каждая сборка была уникальной
    VERSION="$(date +%d.%m-%H%M)"
fi

APP="Versions/Tomass-$VERSION.app"
BIN_OUT="$APP/Contents/MacOS/Tomass"

# Каждая сборка — отдельная версия в Versions/, старые не удаляются (откат в любой момент)
mkdir -p Versions

rm -rf "$APP"
mkdir -p "$(dirname "$BIN_OUT")" "$APP/Contents/Resources"

# Иконка приложения (Finder/Launchpad) — из tomass_logo.png;
# иконка строки меню — из kitten_menubar.png (шаблон, монохромная)
LOGO="tomass_logo.png"
MENUBAR_LOGO="kitten_menubar.png"
if [ -f "$LOGO" ]; then
    cp "$LOGO" "$APP/Contents/Resources/tomass_logo.png"
    ICONSET="$APP/Contents/Resources/AppIcon.iconset"
    mkdir -p "$ICONSET"
    sips -z 16 16 "$LOGO" --out "$ICONSET/icon_16x16.png" >/dev/null
    sips -z 32 32 "$LOGO" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
    sips -z 32 32 "$LOGO" --out "$ICONSET/icon_32x32.png" >/dev/null
    sips -z 64 64 "$LOGO" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
    sips -z 128 128 "$LOGO" --out "$ICONSET/icon_128x128.png" >/dev/null
    sips -z 256 256 "$LOGO" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
    sips -z 256 256 "$LOGO" --out "$ICONSET/icon_256x256.png" >/dev/null
    sips -z 512 512 "$LOGO" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
    sips -z 512 512 "$LOGO" --out "$ICONSET/icon_512x512.png" >/dev/null
    sips -z 1024 1024 "$LOGO" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    rm -rf "$ICONSET"
fi
if [ -f "$MENUBAR_LOGO" ]; then
    cp "$MENUBAR_LOGO" "$APP/Contents/Resources/kitten_menubar.png"
fi

swiftc -O Sources/*.swift -o "$BIN_OUT"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleName</key><string>Tomass</string>
    <key>CFBundleDisplayName</key><string>Tomass</string>
    <key>CFBundleIdentifier</key><string>ru.local.tomass</string>
    <key>CFBundleExecutable</key><string>Tomass</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Tomass</string>
</dict>
</plist>
PLIST

# Подпись: разрешение «Запись экрана» в macOS привязано к кодовой подписи.
# Ad-hoc подпись (-) меняется при каждой пересборке → разрешение сбрасывается.
# Если есть стабильный сертификат (Apple Development или локальный self-signed
# с расширением Code Signing) — подписываем им, и разрешение сохраняется между сборками.
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' 'NF>1{print $2; exit}')
if [ -n "${IDENTITY:-}" ]; then
    echo "Подписываю сертификатом: $IDENTITY"
    # Если связка ключей ждёт пароль (диалог не показать), codesign может зависнуть:
    # ждём 20 секунд, иначе откатываемся на ad-hoc.
    codesign --force --deep --options runtime --sign "$IDENTITY" "$APP" &
    CERT_PID=$!
    ( sleep 20 && kill "$CERT_PID" 2>/dev/null ) &
    WATCH_PID=$!
    wait "$CERT_PID" 2>/dev/null
    SIGNED=$?
    kill "$WATCH_PID" 2>/dev/null
    if [ "$SIGNED" -eq 0 ]; then
        echo "Подписано сертификатом: $IDENTITY"
    else
        echo "Сертификат недоступен (запрос пароля связки ключей?) — ad-hoc."
        echo "Подсказка: запустите ./build.sh из своего Терминала и нажмите «Always Allow» в диалоге ключей."
        codesign --force --deep --sign - "$APP"
    fi
else
    echo "Стабильный сертификат не найден — ad-hoc подпись (разрешение экрана придётся выдать заново)."
    codesign --force --deep --sign - "$APP"
fi

echo "Готово: $APP"
