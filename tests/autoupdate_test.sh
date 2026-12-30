#!/bin/sh
# teja autoupdate against a throwaway HOME, with the macOS tools stubbed. Needs no Mac.
set -eu
unset CDPATH
repo="$(cd "$(dirname "$0")/.." && pwd -P)"
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$work"' EXIT
HOME="$work/home"
export HOME
mkdir -p "$HOME/.hammerspoon" "$work/stubs"
printf '#!/bin/sh\n[ "$1" = write ] && exit 0\nexit 1\n' > "$work/stubs/defaults"
printf '#!/bin/sh\nexit 1\n' > "$work/stubs/pgrep"
printf '#!/bin/sh\nexit 0\n' > "$work/stubs/codesign"
chmod +x "$work/stubs/defaults" "$work/stubs/pgrep" "$work/stubs/codesign"
PATH="$work/stubs:$PATH"

# A source copy with a built app.
src="$work/Teja src"
mkdir -p "$src/bin" "$src/.build/Teja Settings.app/Contents/Frameworks/Sparkle.framework" \
    "$src/.build/Teja Settings.app/Contents/Resources/teja/bin"
cp "$repo/bin/teja" "$repo/bin/teja-autoupdate" "$src/bin/"
cp "$repo/bin/teja" "$repo/bin/teja-autoupdate" "$src/.build/Teja Settings.app/Contents/Resources/teja/bin/"
echo 1.2.0 > "$src/VERSION"
echo 1.2.0 > "$src/.build/Teja Settings.app/Contents/Resources/teja/VERSION"
echo '-- teja.' > "$src/runtime.lua"

config="$HOME/.hammerspoon/init.lua"
managed="$HOME/Applications/Teja Settings.app/Contents/Resources/teja"
line="dofile(\"$managed/init.lua\")"
fail() { echo "FAIL: $*" >&2; cat "$config" >&2; exit 1; }
on() { sh "$src/bin/teja" autoupdate on >/dev/null; }
loaders() { grep -Fxc "$line" "$config" || true; }

# Each of the ways the README and install.sh load Teja is replaced, once.
for old in "dofile(\"$src/init.lua\")" 'dofile(os.getenv("HOME") .. "/Code/teja/init.lua")' \
    'dofile("/opt/homebrew/opt/teja/libexec/init.lua")'; do
    printf 'print(1)\n%s\nprint(2)\n' "$old" > "$config"
    on
    [ "$(loaders)" = 1 ] || fail "not replaced: $old"
    [ "$(wc -l < "$config" | tr -d ' ')" = 3 ] || fail "lines changed around: $old"
done
# A second run changes nothing and loads it once.
cp "$config" "$work/before"
on
cmp -s "$config" "$work/before" || fail 'second run changed the config'
[ "$(readlink "$HOME/.local/bin/teja")" = "$managed/bin/teja" ] || fail 'CLI link'
# Unrelated loaders stay.
printf 'dofile("/x/other/init.lua")\n' > "$config"
on
grep -Fq '/x/other/init.lua' "$config" || fail 'removed an unrelated loader'
[ "$(loaders)" = 1 ] || fail 'loader not added'
# Code it cannot edit safely is left alone.
printf 'local teja = dofile("/x/teja/init.lua")\n' > "$config"
cp "$config" "$work/before"
if on 2>/dev/null; then fail 'edited unsafe code'; fi
cmp -s "$config" "$work/before" || fail 'unsafe config changed'
# An older source copy never downgrades an updated install.
echo 9.0.0 > "$managed/VERSION"
: > "$config"
on
[ "$(cat "$managed/VERSION")" = 9.0.0 ] || fail 'downgraded'
echo 'autoupdate: ok'
