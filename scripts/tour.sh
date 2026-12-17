#!/bin/sh
# Takes a picture of every screen on the plugged in, unlocked iPhone, with
# made-up shows, and copies the pictures to the Mac. The app quits by itself.
#   scripts/tour.sh [folder]      default: lab-out/tour
set -e
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
OUT="${1:-lab-out/tour}"
DEVICE="${DEVICE:-$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && !/unavailable/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F-]{25,}$/) { print $i; exit } }')}"
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Plug it in and unlock it." >&2
  exit 1
fi
xcrun devicectl device process launch --console --terminate-existing --device "$DEVICE" \
  ch.inyourfacecomedy.comedycam -- -tour | grep '^tour:' || true
mkdir -p "$OUT"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier ch.inyourfacecomedy.comedycam --source Library/Caches/tour --destination "$OUT" >/dev/null
find "$OUT" -name '*.png' | sort
