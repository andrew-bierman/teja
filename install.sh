#!/bin/sh
set -eu

cd "$(dirname "$0")"

echo "Building Teja Settings.app..."
sh build-settings.sh

mkdir -p "$HOME/.local/bin"
ln -sf "$PWD/bin/teja" "$HOME/.local/bin/teja"

mkdir -p "$HOME/.hammerspoon"
hs_init="$HOME/.hammerspoon/init.lua"
loader="dofile(\"$PWD/init.lua\")"
if [ ! -f "$hs_init" ]; then
    printf '%s\n' "$loader" > "$hs_init"
elif ! grep -Fq "$PWD/init.lua" "$hs_init"; then
    printf '\n%s\n' "$loader" >> "$hs_init"
fi

echo ""
echo "Installed Teja:"
echo "  CLI:         $HOME/.local/bin/teja"
echo "  Settings:    $PWD/.build/Teja Settings.app"
echo "  Hammerspoon: $hs_init"
echo ""
echo "Next: ensure Hammerspoon has Accessibility permission in System Settings,"
echo "then reload Hammerspoon (or run: teja reload)."
