#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=".build/Teja Settings.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/tmp .build/module-cache
cp Settings-Info.plist "$app/Contents/Info.plist"
version="$(tr -d '[:space:]' < VERSION)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $version" "$app/Contents/Info.plist"
sh build-icon.sh --icns "$app/Contents/Resources/AppIcon.icns"
TMPDIR="$PWD/.build/tmp" nice -n 10 xcrun swiftc -j 2 \
    -module-cache-path "$PWD/.build/module-cache" -parse-as-library TejaSettings.swift \
    -o "$app/Contents/MacOS/TejaSettings"
identity="${TEJA_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application:|Apple Development:/{print $2; exit}')}"
if ! codesign --force --deep --sign "${identity:--}" "$app"; then
    # A locked keychain (SSH, headless installs) cannot use the identity found above.
    [ -n "$identity" ] && [ -z "${TEJA_SIGN_IDENTITY:-}" ] || exit 1
    echo "Signing with '$identity' failed; signing ad-hoc instead." >&2
    codesign --force --deep --sign - "$app"
fi
