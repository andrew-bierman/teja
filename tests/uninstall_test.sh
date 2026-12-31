#!/bin/sh
# Tests bin/teja-uninstall against a throwaway HOME and a fake install. defaults,
# pgrep, open and sleep are replaced on PATH, so nothing on this Mac is touched.
set -eu

repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/uninstall-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT

HOME="$work/home"
STATE="$work/state"
PATH="$work/shims:$PATH"
export HOME STATE PATH

root="$work/teja"
other="$work/other"
config="$HOME/.hammerspoon/init.lua"
cli="$HOME/.local/bin/teja"
case_name=
failures=0

mkdir -p "$work/shims"
cat > "$work/shims/defaults" <<'EOF'
#!/bin/sh
printf 'defaults %s\n' "$*" >> "$STATE/log"
case "$1:$3" in
    read:MJConfigFile) [ -f "$STATE/config-path" ] && cat "$STATE/config-path" ;;
    read:*) grep -Fqx "$3" "$STATE/keys" ;;
    delete:*)
        grep -Fqx "$3" "$STATE/keys" || exit 1
        grep -Fvx "$3" "$STATE/keys" > "$STATE/keys.new" || true
        mv "$STATE/keys.new" "$STATE/keys"
        ;;
    *) exit 1 ;;
esac
EOF
cat > "$work/shims/pgrep" <<'EOF'
#!/bin/sh
printf 'pgrep %s\n' "$*" >> "$STATE/log"
[ -f "$STATE/running" ]
EOF
for name in open sleep; do
    cat > "$work/shims/$name" <<EOF
#!/bin/sh
printf '$name %s\n' "\$*" >> "\$STATE/log"
EOF
done
chmod 755 "$work"/shims/*

fail() {
    failures=$((failures + 1))
    printf 'FAIL %s: %s\n' "$case_name" "$*" >&2
}

fake_install() {
    mkdir -p "$1/bin"
    : > "$1/init.lua"
    : > "$1/runtime.lua"
    : > "$1/bin/teja"
    cp "$repo/bin/teja-uninstall" "$1/bin/teja-uninstall"
    cp "$repo/uninstall.sh" "$1/uninstall.sh"
}

# Start a case from a clean HOME with one install, its CLI link and all settings.
begin() {
    case_name="$1"
    rm -rf "$HOME" "$STATE" "$root" "$other"
    mkdir -p "$HOME/.hammerspoon" "$HOME/.local/bin" "$STATE"
    fake_install "$root"
    ln -s "$root/bin/teja" "$cli"
    : > "$STATE/log"
    for prefix in teja tiles; do
        for name in preferences shortcuts session appOverrides titleOverrides popupSizes pausedDesktops; do
            printf '%s.%s\n' "$prefix" "$name"
        done
    done > "$STATE/keys"
}

# Run the uninstaller and check its exit status.
run() {
    expected="$1"
    shift
    status=0
    sh "$root/bin/teja-uninstall" "$@" > "$STATE/out" 2>&1 || status=$?
    [ "$status" -eq "$expected" ] || {
        fail "exit $status, expected $expected"
        cat "$STATE/out" >&2
    }
}

same() { cmp -s "$1" "$2" || fail "$1 differs from $2"; }
logged() { grep -Fq -- "$1" "$STATE/log" || fail "expected call: $1"; }
not_logged() { ! grep -Fq -- "$1" "$STATE/log" || fail "unexpected call: $1"; }
printed() { grep -Fq -- "$1" "$STATE/out" || fail "expected output: $1"; }
backups() { find "$HOME" -name '*.teja-backup-*' | wc -l | tr -d ' '; }

begin 'removes the loader and keeps every other byte'
printf 'hs.alert("a")\r\n\n  dofile("%s/init.lua") -- teja\n\tlocal x = "caf\303\251"\nreturn x' "$root" > "$config"
printf 'hs.alert("a")\r\n\n\tlocal x = "caf\303\251"\nreturn x' > "$work/expected"
cp "$config" "$work/original"
chmod 640 "$config"
run 0
same "$config" "$work/expected"
case "$(ls -l "$config")" in -rw-r-----*) ;; *) fail 'file mode changed' ;; esac
[ "$(backups)" -eq 1 ] || fail 'expected one backup'
for backup in "$config".teja-backup-*; do same "$backup" "$work/original"; done
[ ! -L "$cli" ] || fail 'CLI link still there'
[ -f "$root/init.lua" ] || fail 'the install itself was deleted'
[ -z "$(find "$HOME/.hammerspoon" -name '.teja-uninstall.*')" ] || fail 'temporary file left behind'

case_name='a second run changes nothing'
cp "$config" "$work/before"
run 0
same "$config" "$work/before"
[ "$(backups)" -eq 1 ] || fail 'second run made another backup'

begin 'removes a loader on the first and on an unterminated last line'
printf 'dofile("%s/init.lua")\nprint(1)\ndofile '"'%s/init.lua'"';' "$root" "$root" > "$config"
printf 'print(1)\n' > "$work/expected"
run 0
same "$config" "$work/expected"

begin 'removes a loader that reaches the install through a symlink'
ln -s "$root" "$HOME/.hammerspoon/teja"
printf 'dofile("%s/.hammerspoon/teja/init.lua")\nprint(1)\n' "$HOME" > "$config"
printf 'print(1)\n' > "$work/expected"
run 0
same "$config" "$work/expected"

begin 'leaves commented-out loaders alone'
{
    printf -- '-- dofile("%s/init.lua")\n' "$root"
    printf -- '--[[\ndofile("%s/init.lua")\n]]\n' "$root"
    printf -- '--[==[ ]]\ndofile("%s/init.lua")\n]==]\n' "$root"
} > "$config"
cp "$config" "$work/before"
run 0
same "$config" "$work/before"
[ "$(backups)" -eq 0 ] || fail 'backup made without a change'

begin 'a comment marker inside a string does not hide the loader'
printf 'print("--[[")\ndofile("%s/init.lua")\n' "$root" > "$config"
printf 'print("--[[")\n' > "$work/expected"
run 0
same "$config" "$work/expected"

begin 'reports a loader mixed with other code instead of breaking it'
printf 'local teja = dofile("%s/init.lua")\nlocal again =\n  dofile("%s/init.lua")\n' "$root" "$root" > "$config"
cp "$config" "$work/before"
run 1
same "$config" "$work/before"
printed 'line 1 of'
printed 'line 3 of'
printed 'not finished'

begin 'reports a loader that continues the line above it'
printf 'local teja = ready and\n  dofile("%s/init.lua")\nlocal n = 1 +\n  dofile("%s/init.lua")\n' "$root" "$root" > "$config"
cp "$config" "$work/before"
run 1
same "$config" "$work/before"
printed 'line 2 of'
printed 'line 4 of'
[ "$(backups)" -eq 0 ] || fail 'backup made without a change'

begin 'a name that only ends like a keyword does not hide the loader'
printf 'local color\ndofile("%s/init.lua")\n' "$root" > "$config"
printf 'local color\n' > "$work/expected"
run 0
same "$config" "$work/expected"

begin 'leaves another copy of Teja alone'
fake_install "$other"
rm "$cli"
ln -s "$other/bin/teja" "$cli"
printf 'dofile("%s/init.lua")\n' "$other" > "$config"
cp "$config" "$work/before"
run 0 --all
same "$config" "$work/before"
[ -L "$cli" ] || fail 'removed the link to another copy'

begin 'leaves a CLI that is not a symlink alone'
rm "$cli"
: > "$cli"
run 0
[ -f "$cli" ] || fail 'removed a regular file'

begin 'stale loaders need --all'
{
    printf 'dofile("%s/gone/teja/init.lua")\n' "$HOME"
    printf 'dofile("/nonexistent/other/init.lua")\n'
} > "$config"
cp "$config" "$work/before"
printf 'dofile("/nonexistent/other/init.lua")\n' > "$work/expected"
run 0
same "$config" "$work/before"
printed 'use --all'
# The whole path is reported, home folder included.
printed "Line 1 loads a missing file: $HOME/gone/teja/init.lua"
run 0 --all
same "$config" "$work/expected"
printed "Stale loader on line 1: $HOME/gone/teja/init.lua"

begin 'a user named teja does not make a path a Teja loader'
printf 'dofile("/Users/teja/gone/init.lua")\n' > "$config"
cp "$config" "$work/before"
run 0 --all
same "$config" "$work/before"

begin 'dry run changes nothing'
touch "$STATE/running"
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
cp "$config" "$work/before"
run 0 --dry-run --purge --all
same "$config" "$work/before"
[ "$(backups)" -eq 0 ] || fail 'dry run made a backup'
[ -L "$cli" ] || fail 'dry run removed the CLI link'
not_logged 'defaults delete'
not_logged 'open '
printed 'Would remove'
printed 'Would reload Hammerspoon'
printed 'Would delete setting teja.preferences'

begin 'settings are kept by default'
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
run 0
not_logged 'defaults delete'
printed 'Saved settings kept'

begin 'purge deletes every setting after the reload'
touch "$STATE/running"
cp "$STATE/keys" "$work/keys"
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
run 0 --purge
while read -r key; do
    logged "defaults delete org.hammerspoon.Hammerspoon $key"
done < "$work/keys"
[ ! -s "$STATE/keys" ] || fail 'settings left behind'
order="$(sed -n -e 's/^open .*/open/p' -e 's/^sleep .*/sleep/p' -e 's/^defaults delete .*/delete/p' "$STATE/log" | uniq | tr '\n' ' ')"
[ "$order" = 'open sleep delete ' ] || fail "wrong order: $order"

begin 'purge skips settings that were never saved'
: > "$STATE/keys"
run 0 --purge
not_logged 'defaults delete'

begin 'reloads a running Hammerspoon'
touch "$STATE/running"
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
run 0
logged 'open -g hammerspoon://teja-action?action=reload'

begin 'does not launch Hammerspoon when it is not running'
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
run 0
not_logged 'open '

begin 'honours --no-reload'
touch "$STATE/running"
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
run 0 --no-reload
not_logged 'open '

begin 'honours MJConfigFile'
mkdir -p "$HOME/dotfiles"
# shellcheck disable=SC2088 # Hammerspoon stores the tilde itself
printf '~/dotfiles/hammerspoon.lua\n' > "$STATE/config-path"
printf 'print(1)\ndofile("%s/init.lua")\n' "$root" > "$HOME/dotfiles/hammerspoon.lua"
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
cp "$config" "$work/before"
printf 'print(1)\n' > "$work/expected"
run 0
same "$HOME/dotfiles/hammerspoon.lua" "$work/expected"
same "$config" "$work/before"

begin 'edits a symlinked config in place'
mkdir -p "$HOME/dotfiles"
printf 'print(1)\ndofile("%s/init.lua")\n' "$root" > "$HOME/dotfiles/init.lua"
ln -s ../dotfiles/init.lua "$config"
printf 'print(1)\n' > "$work/expected"
run 0
[ -L "$config" ] || fail 'config symlink was replaced'
same "$HOME/dotfiles/init.lua" "$work/expected"

begin 'works without a Hammerspoon config'
run 0
printed 'No Hammerspoon config'

begin 'refuses to run outside a Teja install'
rm "$root/runtime.lua"
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
cp "$config" "$work/before"
run 1
same "$config" "$work/before"

begin 'help and bad arguments'
run 0 --help
for flag in --dry-run --purge --all --no-reload; do printed "$flag"; done
run 2 --bogus
[ -L "$cli" ] || fail 'a bad argument still uninstalled'

begin 'uninstall.sh passes its arguments on'
printf 'dofile("%s/init.lua")\n' "$root" > "$config"
sh "$root/uninstall.sh" --dry-run > "$STATE/out" 2>&1 || fail 'uninstall.sh failed'
printed 'Dry run'
[ -L "$cli" ] || fail 'uninstall.sh dropped --dry-run'

[ "$failures" -eq 0 ] || { printf '%s failure(s)\n' "$failures" >&2; exit 1; }
echo 'uninstall tests passed'
