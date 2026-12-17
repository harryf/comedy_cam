#!/bin/sh
# Copies shows from the plugged in, unlocked iPhone into lab-out/shows, with
# their photos, logs, readings and small pictures, for `camlab learn`.
#   scripts/pull.sh            every show not pulled yet
#   scripts/pull.sh <show id>  that show again (the old copy is set aside)
#   scripts/pull.sh --list     what is on the phone
# lab-out is not in the repo: audience pictures never leave this Mac.
set -e
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
APP=ch.inyourfacecomedy.comedycam
DEVICE="${DEVICE:-$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && !/unavailable/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F-]{25,}$/) { print $i; exit } }')}"
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Plug it in and unlock it." >&2
  exit 1
fi
shows() {
  xcrun devicectl device info files --device "$DEVICE" --domain-type appDataContainer \
    --domain-identifier "$APP" --subdirectory Documents 2>/dev/null |
    awk -F"  +" "/Directory/ && \$1 !~ /\\// { print \$1 }"
}
if [ "$1" = "--list" ]; then
  shows
  exit 0
fi
mkdir -p lab-out/shows
# Two phones at one show use the same folder name, so the copy carries the
# phone's: "... 18pro", "... 15promax".
PHONE="$(xcrun devicectl list devices 2>/dev/null | grep -F "$DEVICE" | sed -n 's/.*iPhone \([0-9][^(]*\) (iPhone.*/\1/p' | head -1 | tr 'A-Z' 'a-z' | tr -d ' ')"
shows | while IFS= read -r show; do
  [ -n "$show" ] || continue
  if [ -n "$1" ] && [ "$1" != "$show" ]; then continue; fi
  to="lab-out/shows/$show${PHONE:+ $PHONE}"
  # Pulled before copies carried the phone's name.
  if [ -z "$1" ] && { [ -e "lab-out/shows/$show" ] || [ -e "$(echo "$to" | sed 's/promax$/pro/')" ]; }; then continue; fi
  if [ -e "$to" ]; then
    if [ -z "$1" ]; then continue; fi
    mv "$to" "$to.old-$(date +%H%M%S)"
  fi
  echo "Pulling $show"
  xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
    --domain-identifier "$APP" --source "Documents/$show" --destination "$to" >/dev/null
  echo "  $(find "$to" -type f | wc -l | tr -d ' ') files, $(du -sh "$to" | cut -f1)"
done
echo "Shows are in lab-out/shows. Read them with: swift run camlab learn lab-out/shows/*"
