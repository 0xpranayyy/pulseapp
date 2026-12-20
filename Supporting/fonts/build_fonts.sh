#!/usr/bin/env bash
# Builds the app's static font files from the upstream Allo variable font.
#
# Allo (https://github.com/joshpuckett/allo, OFL-1.1) is variable in optical
# size, weight and roundness. iOS can load a variable font, but naming one
# instance from SwiftUI then needs variation-axis plumbing on every call;
# static instances let `Font.custom("AlloText-SemiBold", ...)` just work and
# keep the PostScript names stable.
#
# Two cuts, by optical size:
#   AlloText-*     opsz 14: UI, body, labels and every number that ticks.
#   AlloDisplay-*  opsz 32: titles and hero figures, 22pt and up. Tighter
#                  spacing and finer detail, drawn to be seen large.
# Both at roundness 30: a touch crisper than Allo's default 50, so dense
# trading screens read as precise rather than cute.
#
# Usage:  Supporting/fonts/build_fonts.sh [python-with-fonttools]
# Needs:  curl, unzip, and a Python with `fonttools` and `brotli` installed.
set -euo pipefail

PY="${1:-python3}"
VERSION="1.2.5"
ROUNDNESS=30
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_FONTS="$ROOT/Pulse/Resources/Fonts"
RENDER_FONTS="$ROOT/Supporting/render/fonts"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

curl -fsSL -o "$WORK/allo.zip" \
  "https://github.com/joshpuckett/allo/releases/download/v$VERSION/Allo-$VERSION.zip" \
  || curl -fsSL -o "$WORK/allo.zip" \
  "https://github.com/joshpuckett/allo/releases/latest/download/Allo-$VERSION.zip"
unzip -q "$WORK/allo.zip" -d "$WORK"
SRC="$WORK/Allo-$VERSION/fonts/variable/AlloVariable.ttf"

mkdir -p "$APP_FONTS" "$RENDER_FONTS"

instance() {  # family  style  opsz  wght
  local family="$1" style="$2" opsz="$3" wght="$4"
  local out="$APP_FONTS/$family-$style.ttf"
  "$PY" -m fontTools.varLib.instancer "$SRC" \
    "opsz=$opsz" "wght=$wght" "ROND=$ROUNDNESS" --quiet -o "$out"
  # Name each file as its own family member, so the PostScript name is
  # exactly "<family>-<style>" whatever the upstream STAT table says.
  "$PY" - "$out" "$RENDER_FONTS/$family-$style.woff2" "$family" "$style" "$wght" <<'PY'
import sys
from fontTools.ttLib import TTFont
path, woff, family, style, weight = sys.argv[1:]
font = TTFont(path)
name = font["name"]
for record in list(name.names):
    if record.nameID in (1, 2, 3, 4, 6, 16, 17, 25):
        name.removeNames(nameID=record.nameID)
pretty = family.replace("Allo", "Allo ")
name.setName(f"{pretty} {style}", 1, 3, 1, 0x409)
name.setName("Regular", 2, 3, 1, 0x409)
name.setName(f"{family}-{style};Pulse", 3, 3, 1, 0x409)
name.setName(f"{pretty} {style}", 4, 3, 1, 0x409)
name.setName(f"{family}-{style}", 6, 3, 1, 0x409)
name.setName(pretty, 16, 3, 1, 0x409)
name.setName(style, 17, 3, 1, 0x409)
font["OS/2"].usWeightClass = int(weight)
font.save(path)
font.flavor = "woff2"
font.save(woff)
PY
}

instance AlloText    Regular  14 400
instance AlloText    Medium   14 500
instance AlloText    SemiBold 14 600
instance AlloText    Bold     14 700
instance AlloDisplay Medium   32 500
instance AlloDisplay SemiBold 32 600
instance AlloDisplay Bold     32 700

cp "$WORK/Allo-$VERSION/OFL.txt" "$APP_FONTS/OFL-Allo.txt"

# Print the PostScript name of every file: these are the names Swift uses,
# and a mismatch fails silently as a system-font fallback.
"$PY" - "$APP_FONTS" <<'PY'
import sys, pathlib
from fontTools.ttLib import TTFont
for f in sorted(pathlib.Path(sys.argv[1]).glob("*.ttf")):
    print(f"{f.name:26s} {TTFont(f)['name'].getDebugName(6)}")
PY
