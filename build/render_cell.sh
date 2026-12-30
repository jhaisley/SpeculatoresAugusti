#!/usr/bin/env bash
# Render an exterior area of the Mojave in Blender: placed objects + blended terrain, as the load order has them.
#
# Usage:  bash build/render_cell.sh X Y [RADIUS] [-- render_cell.py options]
#   X Y      the centre, in WastelandNV game units (e.g. the tent: -76300 2100)
#   RADIUS   objects within this distance are included (default 2500); terrain covers the cells the square around it touches
# Example: bash build/render_cell.sh -76300 2100 2500 -- --target -76350,2150,8700 --heading 135
# Output: textures/_preview/render/cell/*.png (or --out DIR). Add --draft after -- for a quick, low-quality look.
set -euo pipefail

ROOT=/d/dev/fnv/SpeculatoresAugusti
XEDIT="/c/Users/jhaisley/Downloads/xEdit 4.1.5t"
GAMEDATA="/c/Program Files (x86)/Steam/steamapps/common/Fallout New Vegas/Data"
MODDIR="/c/Modlists/VNV/mods/Speculatores Augusti"
BLENDER="/c/Program Files/Blender Foundation/Blender 5.3/blender.exe"

X=${1:?centre X}; Y=${2:?centre Y}; shift 2
R=2500
if [ $# -gt 0 ] && [ "$1" != "--" ]; then R=$1; shift; fi
[ "${1:-}" = "--" ] && shift

tasklist | grep -qi FalloutNV.exe && { echo "close the game first: the plugin is copied into Data for xEdit"; exit 1; }

# 1. xEdit dump of the area, with our installed plugin in the load order (copied into Data for the run only)
mkdir -p "$ROOT/build/out/cell"
grep -v -e '^SpeculatoresAugusti' "$ROOT/build/out/plugins.txt" > "$ROOT/build/out/cellplugins.txt"
printf 'SpeculatoresAugusti.esp\r\n' >> "$ROOT/build/out/cellplugins.txt"
sed -e "s/^  CX = .*;/  CX = $X.0;/" -e "s/^  CY = .*;/  CY = $Y.0;/" -e "s/^  RADIUS = .*;/  RADIUS = $R.0;/" \
  "$ROOT/build/recon/SPXCellDump.pas" > "$XEDIT/Edit Scripts/SPXCellDump.pas"
cp "$MODDIR/SpeculatoresAugusti.esp" "$GAMEDATA/"
trap 'rm -f "$GAMEDATA/SpeculatoresAugusti.esp"' EXIT
rm -f "$ROOT/build/out/cell/refs.tsv" "$ROOT/build/out/cell/land.tsv"
powershell -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$ROOT/build/run_xedit.ps1")" "$(cygpath -w "$XEDIT")" \
  "$(cygpath -w "$ROOT/build/out/cellplugins.txt")" "$(cygpath -w "$ROOT/build/out/cell/xedit.log")" SPXCellDump.pas || true
rm -f "$GAMEDATA/SpeculatoresAugusti.esp"
[ -f "$ROOT/build/out/cell/refs.tsv" ] || { echo "xEdit dump failed: see $XEDIT/FNVScript_log.txt"; exit 1; }
grep -E "cells found|cell dump" "$XEDIT/FNVScript_log.txt" | tail -2

# 2. meshes, textures and terrain
(cd "$ROOT" && uv run build/cellkit.py | grep -v "(not a NIF)")

# 3. render
"$BLENDER" -b --python-exit-code 1 -P "$(cygpath -w "$ROOT/build/render_cell.py")" -- "$@" 2>&1 \
  | grep -E "^(terrain|objects|wrote)|import failed|Traceback|Error:"
