#!/bin/sh
# @raycast.schemaVersion 1
# @raycast.title Teja Toggle Pause All Desktops
# @raycast.mode silent
# @raycast.needsConfirmation false

exec /usr/bin/open -g 'hammerspoon://teja-action?action=toggle_pause_all'
