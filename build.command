#!/bin/bash
# Двойной клик в Finder собирает установщик sWitcher.
cd "$(dirname "$0")"
bash build_app.sh
echo
echo "Окно можно закрыть."
