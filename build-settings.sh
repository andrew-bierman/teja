#!/bin/sh
# Build .build/Teja Settings.app: the Swift app, Sparkle, and a copy of the Lua in Contents/Resources/teja.
# TEJA_SIGN_IDENTITY picks the signing identity ("-" for ad-hoc). TEJA_ARCHS defaults to this Mac's.
set -eu
cd "$(dirname "$0")"
app=".build/Teja Settings.app"
sparkle_version=2.10.1
sparkle_sha=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
sparkle=".build/sparkle-$sparkle_version"
mkdir -p .build/tmp .build/module-cache
if [ ! -d "$sparkle/Sparkle.framework" ]; then
    archive=".build/tmp/Sparkle-$sparkle_version.tar.xz"
    curl -fsSL --retry 3 -o "$archive" \
        "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle_version/Sparkle-$sparkle_version.tar.xz"
    echo "$sparkle_sha  $archive" | shasum -a 256 -c - >/dev/null
    rm -rf "$sparkle"
    mkdir -p "$sparkle"
    tar -xf "$archive" -C "$sparkle"
    rm -f "$archive"
fi

rm -rf "$app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$resources/teja"
cp Settings-Info.plist "$app/Contents/Info.plist"
version="$(tr -d '[:space:]' < VERSION)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $version" "$app/Contents/Info.plist"
sh build-icon.sh --icns "$resources/AppIcon.icns"
cp -R init.lua runtime.lua layout.lua rules.lua session.lua settings.lua tinycast.lua update.lua VERSION bin integrations "$resources/teja/"

# The app is not sandboxed, so Sparkle's XPC services are not needed.
framework="$app/Contents/Frameworks/Sparkle.framework"
cp -R "$sparkle/Sparkle.framework" "$framework"
rm -rf "$framework/XPCServices" "$framework/Versions/B/XPCServices"

slices=''
for arch in ${TEJA_ARCHS:-$(uname -m)}; do
    TMPDIR="$PWD/.build/tmp" nice -n 10 xcrun swiftc -j 2 -target "$arch-apple-macosx14.0" \
        -module-cache-path "$PWD/.build/module-cache" -parse-as-library TejaSettings.swift Updater.swift \
        -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
        -o ".build/tmp/TejaSettings-$arch"
    slices="$slices .build/tmp/TejaSettings-$arch"
done
# shellcheck disable=SC2086 # one path per architecture, none with spaces
xcrun lipo -create $slices -output "$app/Contents/MacOS/TejaSettings"
# shellcheck disable=SC2086
rm -f $slices

identity="${TEJA_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application:|Apple Development:/{print $2; exit}')}"
# Inside out: a framework's helpers must be signed before the framework, and the framework before the app.
sign() {
    options=''
    case "$1" in "Developer ID"*) options='--options runtime --timestamp' ;; esac
    for item in "$framework/Versions/B/Autoupdate" "$framework/Versions/B/Updater.app" "$framework" "$app"; do
        # shellcheck disable=SC2086
        codesign --force $options --sign "$1" "$item" || return 1
    done
}
if ! sign "${identity:--}"; then
    # A locked keychain (SSH, headless installs) cannot use the identity found above.
    [ -n "$identity" ] && [ -z "${TEJA_SIGN_IDENTITY:-}" ] || exit 1
    echo "Signing with '$identity' failed; signing ad-hoc instead." >&2
    sign -
fi
