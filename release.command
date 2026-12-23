#!/bin/bash
# Двойной клик собирает .dmg для публикации: без личного сертификата.
cd "$(dirname "$0")"
SIGN=adhoc bash build_app.sh
echo
echo "Окно можно закрыть."
