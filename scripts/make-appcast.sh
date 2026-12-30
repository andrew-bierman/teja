#!/usr/bin/env bash
# Write the Sparkle appcast for one release, signing the app's zip with the EdDSA key.
#
#   scripts/make-appcast.sh VERSION ZIP OUT_FILE
#
# Needs macOS, SPARKLE_BIN (the pinned Sparkle's bin directory) and SPARKLE_ED_PRIVATE_KEY, which is read
# from the environment, handed to generate_appcast on stdin and never written to disk. DOWNLOAD_PREFIX
# overrides where the zip will be served from (for local update tests).
set -euo pipefail
die() { echo "make-appcast: $*" >&2; exit 1; }
[ "$#" = 3 ] || die "usage: $0 VERSION ZIP OUT_FILE"
version="$1"; zip="$2"; out="$3"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "bad version '$version'"
[ "$(basename "$zip")" = "Teja-$version.zip" ] || die "expected Teja-$version.zip, got $(basename "$zip")"
[ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ] || die "SPARKLE_ED_PRIVATE_KEY is not set"
gen="${SPARKLE_BIN:?SPARKLE_BIN is not set}/generate_appcast"
here="$(cd "$(dirname "$0")" && pwd)"
prefix="${DOWNLOAD_PREFIX:-https://github.com/andrew-bierman/teja/releases/download/v$version/}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$zip" "$work/"
notes="$(awk -v v="v$version" '$1 == "##" { on = ($2 == v) ; next } on' "$here/../CHANGELOG.md" |
    sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')"
[ -n "$notes" ] || die "CHANGELOG.md has no section for v$version"
printf '<pre style="white-space: pre-wrap; font: 13px -apple-system">%s</pre>\n' "$notes" > "$work/Teja-$version.html"
printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$gen" --ed-key-file - --embed-release-notes --maximum-deltas 0 \
    --download-url-prefix "$prefix" -o "$work/appcast.xml" "$work" >&2
"$here/verify-appcast.sh" "$work/appcast.xml" "$version" "$zip" "$prefix"
mv "$work/appcast.xml" "$out"
