#!/bin/sh
set -eu
cd "$(dirname "$0")"
sh build-settings.sh
".build/Teja Settings.app/Contents/MacOS/TejaSettings" --render-demo assets
