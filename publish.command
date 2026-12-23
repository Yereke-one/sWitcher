#!/bin/bash
# Публикует sWitcher на GitHub: код, сайт и установщик. Повторный запуск выкладывает обновление.
set -euo pipefail
cd "$(dirname "$0")"
OWNER="Yereke-one"; REPO="sWitcher"
VERSION="$(sed -n 's/^VERSION="\([^"]*\)".*/\1/p' build_app.sh)"
DMG="sWitcher-$VERSION-release.dmg"
trap 'echo; echo "Остановлено на строке $LINENO. Напишите Claude, что было в этом окне."' ERR

echo "Будет опубликовано для всех: https://github.com/$OWNER/$REPO"
echo "  исходный код, сайт и установщик версии $VERSION"
read -r -p "Продолжить? Введите да и нажмите Enter: " ANSWER
case "$ANSWER" in да|Да|ДА|lf|yes|y) ;; *) echo "Отменено, ничего не опубликовано."; exit 0 ;; esac

# GitHub CLI — официальная программа GitHub для входа и публикации.
if command -v gh >/dev/null 2>&1; then
    GH="$(command -v gh)"
else
    TOOLS="$HOME/Library/Caches/sWitcher-publish"; GH="$TOOLS/gh"
    if [ ! -x "$GH" ]; then
        echo "Скачиваю GitHub CLI с github.com/cli/cli…"
        TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/cli/cli/releases/latest | sed 's#.*/v##')"
        ARCH="$(uname -m | sed 's/x86_64/amd64/')"; NAME="gh_${TAG}_macOS_${ARCH}"
        BASE="https://github.com/cli/cli/releases/download/v$TAG"; TMP="$(mktemp -d)"
        curl -fsSL -o "$TMP/$NAME.zip" "$BASE/$NAME.zip"
        curl -fsSL -o "$TMP/sums.txt" "$BASE/gh_${TAG}_checksums.txt"
        (cd "$TMP" && grep " $NAME.zip\$" sums.txt | shasum -a 256 -c -) || { echo "Контрольная сумма не совпала, файл не используем"; exit 1; }
        unzip -q "$TMP/$NAME.zip" -d "$TMP"
        mkdir -p "$TOOLS"; cp "$TMP/$NAME/bin/gh" "$GH"
    fi
fi

LOGIN="$("$GH" api user --jq .login 2>/dev/null || true)"
if [ "$LOGIN" != "$OWNER" ]; then
    echo "Войдите в GitHub как $OWNER: код из этого окна нужно ввести на странице в браузере."
    "$GH" auth login --hostname github.com --git-protocol https --web
    LOGIN="$("$GH" api user --jq .login)"
fi
[ "$LOGIN" = "$OWNER" ] || { echo "Вы вошли как $LOGIN, а нужен $OWNER. Ничего не опубликовано."; exit 1; }

echo "Собираю установщик…"
SIGN=adhoc bash build_app.sh
[ -f "$DMG" ] || { echo "Установщик $DMG не найден"; exit 1; }

ID="$("$GH" api user --jq .id)"
[ -d .git ] || git init -q -b main
git config user.name "$OWNER"
git config user.email "$ID+$OWNER@users.noreply.github.com"   # почта не раскрывается
git add -A
if git grep --cached -Iq "/Users/$(whoami)"; then echo "В коде есть личные пути, публикация остановлена"; exit 1; fi
git diff --cached --quiet || git commit -q -m "sWitcher $VERSION"

if "$GH" repo view "$OWNER/$REPO" >/dev/null 2>&1; then
    git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$OWNER/$REPO.git"
    git -c credential.helper= -c credential.helper="!\"$GH\" auth git-credential" push -u origin main
else
    "$GH" repo create "$OWNER/$REPO" --public --source . --remote origin --push \
        --description "Переключатель раскладки для macOS: казахский, русский, английский"
fi

NOTES="$(mktemp)"
cat > "$NOTES" <<TEXT
Бета. Нужны macOS 14 или новее и Mac с процессором Apple.

Программа не проверена Apple, поэтому при первом запуске откройте «Системные настройки» → «Конфиденциальность и безопасность» и нажмите «Всё равно открыть».

SHA-256: \`$(shasum -a 256 "$DMG" | cut -d' ' -f1)\`
TEXT
if "$GH" release view "v$VERSION" --repo "$OWNER/$REPO" >/dev/null 2>&1; then
    "$GH" release upload "v$VERSION" "$DMG" --clobber --repo "$OWNER/$REPO"
    "$GH" release edit "v$VERSION" --notes-file "$NOTES" --repo "$OWNER/$REPO"
else
    "$GH" release create "v$VERSION" "$DMG" --title "sWitcher $VERSION (бета)" --notes-file "$NOTES" --repo "$OWNER/$REPO"
fi

SITE="https://yereke-one.github.io/$REPO/"
"$GH" api "repos/$OWNER/$REPO/pages" >/dev/null 2>&1 || \
    "$GH" api -X POST "repos/$OWNER/$REPO/pages" -f "source[branch]=main" -f "source[path]=/docs" >/dev/null
"$GH" repo edit "$OWNER/$REPO" --homepage "$SITE" --add-topic macos --add-topic kazakh --add-topic keyboard-layout

echo
echo "Опубликовано."
echo "Код:        https://github.com/$OWNER/$REPO"
echo "Установщик: https://github.com/$OWNER/$REPO/releases/latest"
echo "Сайт:       $SITE  (появится через несколько минут)"
