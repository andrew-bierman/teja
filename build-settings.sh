#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=".build/Teja Settings.app"
mkdir -p "$app/Contents/MacOS" .build/tmp .build/module-cache
cp Settings-Info.plist "$app/Contents/Info.plist"
TMPDIR="$PWD/.build/tmp" nice -n 10 xcrun swiftc -j 2 \
    -module-cache-path "$PWD/.build/module-cache" -parse-as-library TejaSettings.swift \
    -o "$app/Contents/MacOS/TejaSettings"
identity="${TEJA_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application:|Apple Development:/{print $2; exit}')}"
codesign --force --deep --sign "${identity:--}" "$app"
