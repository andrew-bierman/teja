#!/usr/bin/env bash
# Check an appcast before it is published: one entry for VERSION that downloads ZIP, with its real length,
# an EdDSA signature, a minimum macOS and release notes.
#
#   scripts/verify-appcast.sh APPCAST VERSION ZIP URL_PREFIX
set -euo pipefail
die() { echo "verify-appcast: $*" >&2; exit 1; }
[ "$#" = 4 ] || die "usage: $0 APPCAST VERSION ZIP URL_PREFIX"
file="$1"; version="$2"; zip="$3"; prefix="$4"
xmllint --noout "$file" || die "not well-formed XML"
x() { xmllint --xpath "string($1)" "$file" 2>/dev/null; }
item="//*[local-name()='item']"
[ "$(xmllint --xpath "count($item)" "$file")" = 1 ] || die "expected exactly one item"
enclosure="$item/*[local-name()='enclosure']"
[ "$(x "$item/*[local-name()='version']")" = "$version" ] || die "sparkle:version is not $version"
[ "$(x "$enclosure/@url")" = "$prefix$(basename "$zip")" ] || die "unexpected enclosure url"
[ -n "$(x "$enclosure/@*[local-name()='edSignature']")" ] || die "no sparkle:edSignature (does the key match SUPublicEDKey?)"
[ "$(x "$enclosure/@length")" = "$(wc -c < "$zip" | tr -d ' ')" ] || die "enclosure length is not the zip's size"
[ -n "$(x "$item/*[local-name()='minimumSystemVersion']")" ] || die "no sparkle:minimumSystemVersion"
[ -n "$(x "$item/*[local-name()='description']")" ] || die "no release notes"
echo "appcast ok: Teja $version"
