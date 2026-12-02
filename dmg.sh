#!/bin/bash
# Сборка дистрибутивного DMG: окно с фоном, Tomass.app слева и стрелка к Applications справа.
# Использование: ./dmg.sh [версия]   (по умолчанию — последняя собранная из Versions/)
set -euo pipefail
cd "$(dirname "$0")"

# --- inputs ---
VERSION="${1:-}"
if [ -z "$VERSION" ]; then
    VERSION=$(ls Versions/ | sed -E 's/Tomass-([0-9.]+)\.app/\1/' | sort -V | tail -1)
fi
APP="Versions/Tomass-$VERSION.app"
DMG="Versions/Tomass-$VERSION.dmg"

[ -d "$APP" ] || { echo "Нет приложения: $APP"; exit 1; }

# --- background ---
BG_IMG="dmg_background.png"
if [ ! -f "$BG_IMG" ]; then
    echo "Нет $BG_IMG — окошко будет без фонового рисунка."
fi

# --- staging ---
STAGE=$(mktemp -d /tmp/tomass-dmg.XXXXXX)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/Tomass.app"
ln -s /Applications "$STAGE/Applications"
if [ -f "$BG_IMG" ]; then
    cp "$BG_IMG" "$STAGE/background.png"
fi

VOLNAME="Tomass $VERSION"
RAW="$STAGE.raw.dmg"
rm -f "$RAW" "$DMG"

# --- create rw image ---
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -format UDRW -fs HFS+ -size 80m "$RAW" >/dev/null

# --- layout via Finder (иконки, окно, фон) ---
hdiutil attach "$RAW" -nobrowse >/dev/null
VOL="/Volumes/$VOLNAME"
[ -d "$VOL" ] || { echo "Не смонтировался образ: $VOL"; exit 1; }

osascript <<EOF || echo "WARN: Finder layout failed — installer content correct anyway"
set bgFile to POSIX file "$VOL/background.png"
tell application "Finder"
    tell disk "$VOLNAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {0, 0, 800, 480}
        set theViewOptions to the icon view options of container window
        set arrangement of theViewOptions to not arranged
        set icon size of theViewOptions to 100
        set background picture of theViewOptions to bgFile
        set position of item "Tomass.app" of container window to {160, 200}
        set position of item "Applications" of container window to {620, 200}
        close
        open
    end tell
end tell
EOF

# Прячем файл фона после регистрации (флаг хранится в ФС и переживёт конвертацию)
chflags hidden "$VOL/background.png" 2>/dev/null || true

sync; sleep 2
hdiutil detach "$VOL" >/dev/null 2>&1 || hdiutil detach -force "$VOL" >/dev/null

# --- compress to final read-only dmg ---
hdiutil convert "$RAW" -format UDZO -o "$DMG" >/dev/null
rm -f "$RAW"

echo "Готово: $DMG"
