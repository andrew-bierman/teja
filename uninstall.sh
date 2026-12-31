#!/bin/sh
# Undo install.sh. Takes the same options as bin/teja-uninstall; see --help.
set -eu

exec sh "$(dirname "$0")/bin/teja-uninstall" "$@"
