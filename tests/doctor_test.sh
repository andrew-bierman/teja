#!/bin/sh
# Exercises bin/teja-doctor against a temporary HOME, a copied install root, and fake macOS tools.
# Run from anywhere: sh tests/doctor_test.sh
set -u
unset CDPATH NO_COLOR

repo="$(cd -P "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/teja-doctor.XXXXXX")" || exit 1
work="$(cd -P "$work" && pwd)"
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

shims="$work/shims"
mkdir -p "$shims"

shim() {
    { printf '#!/bin/sh\n'; cat; } > "$shims/$1"
    chmod 755 "$shims/$1"
}

shim uname <<'SHIM'
printf '%s\n' "${FAKE_UNAME:-Darwin}"
SHIM
shim sw_vers <<'SHIM'
printf '15.5\n'
SHIM
shim pgrep <<'SHIM'
exit "${FAKE_PGREP_STATUS:-0}"
SHIM
shim codesign <<'SHIM'
exit "${FAKE_CODESIGN_STATUS:-0}"
SHIM
shim hs <<'SHIM'
printf '%s\n' "${FAKE_ACCESSIBILITY:-true}"
SHIM
# "defaults read <domain> <key>" prints the file named <domain>.<key>, or fails like the real tool.
shim defaults <<'SHIM'
[ "$1" = read ] || exit 64
cat "$HOME/defaults/$2.$3" 2>/dev/null
SHIM

passed=0
failed=0
name=''
home=''
root=''
output=''
status=0

# Copies the files teja-doctor inspects, with a stand-in for the compiled Settings helper.
make_root() {
    mkdir -p "$1/bin" "$1/.build/Teja Settings.app/Contents/MacOS"
    cp "$repo"/*.lua "$repo/VERSION" "$1/"
    cp "$repo/bin/teja" "$repo/bin/teja-doctor" "$1/bin/"
    printf '#!/bin/sh\n' > "$1/.build/Teja Settings.app/Contents/MacOS/TejaSettings"
    chmod 755 "$1/bin/teja" "$1/bin/teja-doctor" "$1/.build/Teja Settings.app/Contents/MacOS/TejaSettings"
}

set_default() {
    printf '%s\n' "$2" > "$home/defaults/$1"
}

write_config() {
    printf '%s\n' "$@" > "$home/.hammerspoon/init.lua"
}

# Starts a case from a healthy setup, which each case then breaks in one way.
begin() {
    name="$1"
    home="$work/case$((passed + failed))-home"
    root="$work/case$((passed + failed))-teja"
    mkdir -p "$home/.hammerspoon" "$home/.local/bin" "$home/Applications/Hammerspoon.app" "$home/defaults"
    make_root "$root"
    ln -s "$root/bin/teja" "$home/.local/bin/teja"
    write_config "dofile(\"$root/init.lua\")"
    set_default com.apple.dock.mru-spaces 0
}

doctor() {
    output="$(HOME="$home" PATH="$shims:$home/.local/bin:/usr/bin:/bin" "$root/bin/teja-doctor" "$@" 2>&1)"
    status=$?
}

check() {
    if [ "$1" -eq 0 ]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        printf 'FAIL %s: %s\n--- output, exit %s ---\n%s\n---\n' "$name" "$2" "$status" "$output"
    fi
}

exits() {
    [ "$status" -eq "$1" ]
    check $? "expected exit $1"
}

prints() {
    printf '%s\n' "$output" | grep -Fq -- "$1"
    check $? "expected output to contain: $1"
}

omits() {
    ! printf '%s\n' "$output" | grep -Fq -- "$1"
    check $? "expected output not to contain: $1"
}

begin 'healthy setup'
doctor --strict
exits 0
prints '0 failed, 0 warned'
prints "Teja $(tr -d '[:space:]' < "$repo/VERSION") at $root"
prints 'loads this copy of Teja'

begin 'quiet healthy setup prints nothing'
doctor --quiet
exits 0
[ -z "$output" ]
check $? 'expected no output'

begin 'nothing is modified'
before="$(find "$home" "$root" -type f -exec cksum {} + | sort)"
doctor
after="$(find "$home" "$root" -type f -exec cksum {} + | sort)"
[ "$before" = "$after" ]
check $? 'expected files to be unchanged'

begin 'missing loader'
write_config 'hs.alert.show("hello")'
doctor
exits 1
prints 'does not load Teja'
prints "dofile(\"$root/init.lua\")"

begin 'missing config file'
rm "$home/.hammerspoon/init.lua"
doctor
exits 1
prints 'is missing or unreadable'
prints "dofile(\"$root/init.lua\")"

begin 'commented loaders do not count'
write_config "-- dofile(\"$root/init.lua\")" '--[[' "dofile(\"$root/init.lua\")" ']]'
doctor
exits 1
prints 'does not load Teja'

begin 'trailing comment after a loader'
write_config "dofile('$root/init.lua') -- dofile(\"/gone/teja/init.lua\")"
doctor --strict
exits 0

begin 'stale loader path'
write_config "dofile(\"$work/moved/teja/init.lua\")"
doctor
exits 1
prints "$work/moved/teja/init.lua, which does not exist"
prints 'stops the rest of that config'
prints "dofile(\"$root/init.lua\")"
omits 'does not load Teja'

begin 'stale loader beside a good one'
write_config "dofile(\"$work/moved/teja/init.lua\")" "dofile(\"$root/init.lua\")"
doctor
exits 1
prints 'which does not exist'
prints 'loads this copy of Teja'

begin 'duplicate loaders'
write_config "dofile(\"$root/init.lua\")" "dofile('$root/init.lua')"
doctor
exits 1
prints 'loads Teja 2 times'

begin 'duplicate loaders reached through a symlink'
ln -s "$root" "$home/teja-link"
write_config "dofile(\"$root/init.lua\")" "dofile(\"$home/teja-link/init.lua\")"
doctor
exits 1
prints 'loads Teja 2 times'

begin 'loader for another copy of Teja'
make_root "$home/other"
write_config "dofile(\"$home/other/init.lua\")"
doctor
exits 0
prints "loads a different copy of Teja, $home/other"
omits 'does not load Teja'

begin 'unrelated dofile is ignored'
mkdir -p "$home/.hammerspoon/other"
printf 'return {}\n' > "$home/.hammerspoon/other/init.lua"
write_config 'dofile("other/init.lua")' "dofile(\"$root/init.lua\")"
doctor --strict
exits 0

begin 'missing dofile target that is not Teja'
write_config 'dofile("gone/init.lua")' "dofile(\"$root/init.lua\")"
doctor
exits 0
prints 'loads gone/init.lua, which does not exist'
prints 'correct or remove that line'
omits 'stops the rest of that config'
doctor --strict
exits 1

begin 'loader passed to pcall after a one-line block comment'
write_config "--[[ old ]] pcall(dofile, \"$root/init.lua\")"
doctor --strict
exits 0
prints 'loads this copy of Teja'

begin 'loader built from an expression'
write_config 'dofile(os.getenv("HOME") .. "/Code/teja/init.lua")'
doctor
exits 0
prints 'an expression that teja-doctor cannot check'

begin 'MJConfigFile is honoured'
mkdir -p "$home/.config/hammerspoon"
printf 'dofile("%s/init.lua")\n' "$root" > "$home/.config/hammerspoon/init.lua"
rm "$home/.hammerspoon/init.lua"
# shellcheck disable=SC2088 # The literal tilde is what Hammerspoon stores.
set_default org.hammerspoon.Hammerspoon.MJConfigFile '~/.config/hammerspoon/init.lua'
doctor --strict
exits 0
prints "custom config, $home/.config/hammerspoon/init.lua"

begin 'loader in the default config is not enough with MJConfigFile'
printf 'hs.alert.show("hello")\n' > "$home/custom.lua"
set_default org.hammerspoon.Hammerspoon.MJConfigFile "$home/custom.lua"
doctor
exits 1
prints "$home/custom.lua does not load Teja"

begin 'MJConfigFile points at Teja itself'
rm "$home/.hammerspoon/init.lua"
set_default org.hammerspoon.Hammerspoon.MJConfigFile "$root/init.lua"
doctor --strict
exits 0
prints 'uses this copy of Teja as its config'

begin 'missing core file'
rm "$root/session.lua"
doctor
exits 1
prints "missing from $root: session.lua"

begin 'missing settings helper'
rm -r "$root/.build"
doctor
exits 0
prints 'Teja Settings app is missing'
prints 'sh build-settings.sh'
doctor --strict
exits 1
doctor --quiet
exits 0
prints 'Teja Settings app is missing'
omits 'Hammerspoon is running'

begin 'invalid settings signature'
FAKE_CODESIGN_STATUS=1
export FAKE_CODESIGN_STATUS
doctor
unset FAKE_CODESIGN_STATUS
exits 0
prints 'invalid signature'

# A real /Applications/Hammerspoon.app satisfies the check, so this case only runs without one.
if [ ! -d /Applications/Hammerspoon.app ]; then
    begin 'Hammerspoon is not installed'
    rmdir "$home/Applications/Hammerspoon.app"
    doctor
    exits 1
    prints 'brew install --cask hammerspoon'
fi

begin 'Hammerspoon is not running'
FAKE_PGREP_STATUS=1
export FAKE_PGREP_STATUS
doctor
unset FAKE_PGREP_STATUS
exits 0
prints 'Hammerspoon is not running'
prints 'Could not check Accessibility permission'

begin 'Accessibility is denied'
FAKE_ACCESSIBILITY=false
export FAKE_ACCESSIBILITY
doctor
unset FAKE_ACCESSIBILITY
exits 1
prints 'no Accessibility permission'

begin 'teja command belongs to another copy'
make_root "$home/other"
ln -sf "$home/other/bin/teja" "$home/.local/bin/teja"
doctor
exits 0
prints "which belongs to $home/other"

begin 'teja command is installed but not on PATH'
output="$(HOME="$home" PATH="$shims:/usr/bin:/bin" "$root/bin/teja-doctor" 2>&1)"
status=$?
exits 0
prints 'installed in ~/.local/bin, which is not on PATH'

begin 'macOS settings that affect tiling'
set_default com.apple.WindowManager.GloballyEnabled 1
set_default com.apple.spaces.spans-displays 1
rm "$home/defaults/com.apple.dock.mru-spaces"
doctor
exits 0
prints 'Stage Manager is on'
prints 'Displays share one Space'
prints 'reorders Desktops by recent use'
prints '0 failed, 3 warned'

begin 'Homebrew install'
prefix="$home/homebrew"
root="$prefix/Cellar/teja/9.9.9/libexec"
make_root "$root"
mkdir -p "$prefix/opt"
ln -s ../Cellar/teja/9.9.9 "$prefix/opt/teja"
ln -sf "$root/bin/teja" "$home/.local/bin/teja"
write_config "dofile(\"$prefix/opt/teja/libexec/init.lua\")"
doctor --strict
exits 0
write_config ''
doctor
exits 1
prints "dofile(\"$prefix/opt/teja/libexec/init.lua\")"
write_config "dofile(\"$root/init.lua\")"
doctor
exits 0
prints 'versioned Homebrew path'

begin 'run through a symlink'
ln -s "$root/bin/teja-doctor" "$home/.local/bin/teja-doctor"
output="$(HOME="$home" PATH="$shims:$home/.local/bin:/usr/bin:/bin" "$home/.local/bin/teja-doctor" --strict 2>&1)"
status=$?
exits 0
prints "at $root"

begin 'not macOS'
FAKE_UNAME=Linux
export FAKE_UNAME
doctor
unset FAKE_UNAME
exits 1
prints 'Teja only runs on macOS; this is Linux'

begin 'help'
doctor --help
exits 0
prints 'Usage: teja-doctor'

begin 'unknown option'
doctor --fix
exits 2
prints 'unknown option: --fix'

printf '%s passed, %s failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
