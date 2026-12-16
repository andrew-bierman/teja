#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=".build/Teja Settings.app"
mkdir -p "$app/Contents/MacOS" .build/tmp .build/module-cache
cp Settings-Info.plist "$app/Contents/Info.plist"
TMPDIR="$PWD/.build/tmp" nice -n 10 xcrun swiftc -j 2 \
    -module-cache-path "$PWD/.build/module-cache" -parse-as-library TejaSettings.swift \
    -o "$app/Contents/MacOS/TejaSettings"
