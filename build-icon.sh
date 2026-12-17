#!/bin/sh
set -eu

cd "$(dirname "$0")"
mkdir -p .build/tmp .build/module-cache

bin=".build/TejaIcon"
if [ ! -x "$bin" ] || [ TejaIcon.swift -nt "$bin" ]; then
    TMPDIR="$PWD/.build/tmp" nice -n 10 xcrun swiftc -j 2 \
        -module-cache-path "$PWD/.build/module-cache" -parse-as-library TejaIcon.swift \
        -o "$bin"
fi

build_icns() {
    dest="$1"
    iconset="$PWD/.build/tmp/AppIcon.iconset"
    rm -rf "$iconset"
    "$bin" --iconset "$iconset"
    mkdir -p "$(dirname "$dest")"
    iconutil -c icns "$iconset" -o "$dest"
    rm -rf "$iconset"
}

if [ "${1-}" = "--icns" ] && [ $# -eq 2 ]; then
    build_icns "$2"
    exit 0
fi

mkdir -p assets
"$bin" --mark assets/teja-mark.png --icon assets/teja-icon.png
build_icns ".build/Teja Settings.app/Contents/Resources/AppIcon.icns"
