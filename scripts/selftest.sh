#!/bin/sh
# Runs a show without hands on the plugged in, unlocked iPhone: start, stop
# four seconds in, and print how long Stop took and how long the screen
# stood still. The app quits by itself at the end. `scripts/selftest.sh
# comedian` or `crowd` runs that mode whatever the setting; both print what
# the show has written for learning.
set -e
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DEVICE="${DEVICE:-$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && !/unavailable/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F-]{25,}$/) { print $i; exit } }')}"
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Plug it in and unlock it." >&2
  exit 1
fi
xcrun devicectl device process launch --console --terminate-existing --device "$DEVICE" \
  ch.inyourfacecomedy.comedycam -- -selftest "$@"
