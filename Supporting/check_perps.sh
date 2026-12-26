#!/bin/bash
# Looks inside a built app for perps. With PULSE_APP_STORE=1 there must be no
# trace; in every other build they must be found, which also proves that this
# check can see them. Usage: check_perps.sh <Pulse.ipa or Pulse.app>
set -euo pipefail
# Bytes, not letters: a Mac's grep and sort stop at anything that isn't UTF-8,
# and an app is full of it.
export LC_ALL=C

APP=$1
if [[ "$APP" = *.ipa ]]; then
  OPENED=$(mktemp -d)
  unzip -q "$APP" -d "$OPENED"
  APP=$(find "$OPENED/Payload" -maxdepth 1 -name "*.app" | head -1)
fi
[ -d "$APP" ] || { echo "No app at $1"; exit 1; }

FOUND=$(mktemp)
# Pulse's own files. Frameworks from others are listed apart: their words
# aren't ours, but it's worth knowing they're there.
while IFS= read -r -d '' file; do
  hits=$( { strings -a - "$file" 2>/dev/null || true; } | { grep -E "[Pp]erps|Perp[A-Z]|[Pp]erpetual" || true; } | sort -u)
  [ -n "$hits" ] || continue
  name=${file#"$APP/"}
  if [[ "$name" = Frameworks/* ]]; then
    echo "In another maker's framework, $name:"; echo "$hits" | cut -c1-120 | head -5
  else
    echo "$hits" | sed "s|^|$name: |" | cut -c1-200 >> "$FOUND"
  fi
done < <(find "$APP" -type f -print0)

COUNT=$(wc -l < "$FOUND" | tr -d ' ')
if [ "${PULSE_APP_STORE:-}" = 1 ]; then
  if [ "$COUNT" != 0 ]; then
    echo "Perps are still in the App Store version ($COUNT):"; head -40 "$FOUND"
    exit 1
  fi
  echo "No perps in the App Store version."
else
  if [ "$COUNT" = 0 ]; then
    echo "Perps should be in this build, and weren't found."
    exit 1
  fi
  echo "Perps are in this build ($COUNT mentions)."
fi
