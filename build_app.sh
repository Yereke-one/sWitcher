#!/bin/bash
# Собирает sWitcher.app и установочный образ sWitcher-<версия>.dmg в папке проекта.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="0.5.1"; BUILD="8"; ID="kz.switcher.app"
# Журнал сборки: по нему видно, что пошло не так. Набранного текста в нём нет.
exec > >(tee build.log) 2>&1
echo "$(date '+%F %T')  sWitcher $VERSION  macOS $(sw_vers -productVersion)  $(uname -m)"
swift --version 2>&1 | head -1

echo "Собираю sWitcher…"
swift build -c release --product sWitcher
BIN="$(swift build -c release --product sWitcher --show-bin-path 2>/dev/null | tail -1)/sWitcher"
[ -x "$BIN" ] || BIN=".build/release/sWitcher"
[ -x "$BIN" ] || { echo "ОШИБКА: сборка прошла, но готовый файл не найден"; exit 1; }

# Временная папка вне «Документов»: iCloud добавляет к файлам метки, из-за которых ломается подпись.
STAGE="$(mktemp -d)"
ICONS="$(mktemp -d)"
trap 'rm -rf "$STAGE" "$ICONS"' EXIT
APP="$STAGE/sWitcher.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Dictionaries"
cp "$BIN" "$APP/Contents/MacOS/sWitcher"
# Убираем отладочные записи: в них пути к папкам на этом Mac.
strip -S "$APP/Contents/MacOS/sWitcher"
if [ -n "${SIGN:-}" ] && LC_ALL=C grep -q "$HOME" "$APP/Contents/MacOS/sWitcher"; then
    echo "ОШИБКА: в программе остались пути с именем пользователя, публиковать нельзя"; exit 1
fi
cp Sources/SwitcherCore/Resources/*.txt "$APP/Contents/Resources/Dictionaries/"
cp Assets/AppIcon.icns LICENSE DATA_LICENSES.md "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>sWitcher</string>
<key>CFBundleExecutable</key><string>sWitcher</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleDevelopmentRegion</key><string>ru</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# Слоёный значок для macOS 26 и новее. Не вышло — остаётся обычный AppIcon.icns.
# Чтобы собрать только с обычным: ICON=classic bash build_app.sh
if [ "${ICON:-layered}" = "layered" ] && xcrun actool "$PWD/Assets/AppIcon.icon" --compile "$ICONS" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 14.0 --output-partial-info-plist "$ICONS/icon.plist" >"$ICONS/log" 2>&1 \
    && [ -f "$ICONS/Assets.car" ]; then
    cp "$ICONS/Assets.car" "$APP/Contents/Resources/"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
    echo "Значок: слоёный"
else
    echo "Значок: обычный"; tail -5 "$ICONS/log" 2>/dev/null || true
fi
xattr -cr "$APP"

# Подпись сертификатом постоянна, и «Универсальный доступ» переживает обновления.
# Без сертификата подпись новая при каждой сборке, и разрешение приходится выдавать заново.
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
# SIGN=adhoc — для публикации: в личном сертификате Apple Development видны имя и почта владельца.
[ "${SIGN:-}" != "adhoc" ] || IDENTITIES=""
SIGNER="$(echo "$IDENTITIES" | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
[ -n "$SIGNER" ] || SIGNER="$(echo "$IDENTITIES" | awk -F'"' '/Apple Development/ {print $2; exit}')"
if [ -n "$SIGNER" ] && codesign --force --timestamp=none --sign "$SIGNER" "$APP"; then
    echo "Подпись: сертификат Apple"
else
    codesign --force --sign - "$APP"
    echo "Подпись: без сертификата"
fi
codesign --verify --strict "$APP"

hdiutil detach "/Volumes/sWitcher" -quiet 2>/dev/null || true
ln -s /Applications "$STAGE/Applications"
DMG="sWitcher-$VERSION${SIGN:+-release}.dmg"
rm -f "$DMG"
hdiutil create -volname "sWitcher" -srcfolder "$STAGE" -ov -format UDZO -quiet "$DMG"

# Если подпись не та, что у установленной версии, старое разрешение только мешает: сбрасываем его для sWitcher.
requirement() { codesign -d -r- "$1" 2>/dev/null | grep designated || true; }
OLD=""
for P in "/Applications/sWitcher.app" "$HOME/Applications/sWitcher.app"; do
    if [ -d "$P" ]; then OLD="$(requirement "$P")"; break; fi
done
if [ -n "${SIGN:-}" ]; then
    # Сборка для публикации не трогает установленную у вас программу.
    shasum -a 256 "$DMG"
    echo "Готово для публикации: $DMG"
    exit 0
fi
if [ "$OLD" != "$(requirement "$APP")" ]; then
    tccutil reset Accessibility "$ID" >/dev/null 2>&1 || true
    echo "Разрешение «Универсальный доступ» нужно выдать заново"
fi
pkill -x sWitcher 2>/dev/null || true
# Версии до 0.4 ставились сюда; вторая копия мешала бы новой.
rm -rf "$HOME/Applications/sWitcher.app"

open "$DMG"
echo "Готово: $DMG. Перетащите sWitcher на папку Applications и откройте его оттуда."
