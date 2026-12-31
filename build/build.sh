#!/usr/bin/env bash
# Build SpeculatoresAugusti.esp with xEdit, then install plugin + assets into the MO2 mod folder.
#
# Usage:  bash build/build.sh launch   # runs xEdit to completion (no clicks)
#         bash build/build.sh finish   # post-save fixups, compiles changed scripts (geckcmp), installs
set -euo pipefail

ROOT=/d/dev/fnv/SpeculatoresAugusti
XEDIT="/c/Users/jhaisley/Downloads/xEdit 4.1.5t"   # 4.1.5r+ honors -autoload/-autoexit in script mode
GAMEDATA="/c/Program Files (x86)/Steam/steamapps/common/Fallout New Vegas/Data"
MODDIR="/c/Modlists/VNV/mods/Speculatores Augusti"
LOG="$ROOT/build/out/build.log"
APPPLUG="$LOCALAPPDATA/FalloutNV/plugins.txt"

case "${1:-}" in
  launch)
    mkdir -p "$ROOT/build/out"
    rm -f "$LOG" "$ROOT/build/out/records.tsv" "$ROOT/build/out/xedit.log"
    # fresh build: SpeculatoresAugusti.esp is created new each run. The installed (GECK-compiled) plugin
    # is loaded beside it as SpeculatoresAugustiPrev.esp so compiled scripts with unchanged source carry
    # over and FormIDs come from build/formids.tsv. xEdit reads a copy of the load order (build/out/plugins.txt).
    rm -f "$GAMEDATA/SpeculatoresAugusti.esp" "$GAMEDATA/SpeculatoresAugustiPrev.esp"
    if [ -f "$MODDIR/SpeculatoresAugusti.esp" ]; then cp "$MODDIR/SpeculatoresAugusti.esp" "$GAMEDATA/SpeculatoresAugustiPrev.esp"; fi
    # the build's own load order (xEdit -P:); the real plugins.txt is never touched
    BUILDPLUG="$ROOT/build/out/plugins.txt"
    # only plugins that exist in Data (a missing one, e.g. FalloutNV_lang.esp, may force Module Selection)
    : > "$BUILDPLUG"
    tr -d '\r' < "$APPPLUG" | grep -v -e '^SpeculatoresAugusti' -e '^#' -e '^$' | while IFS= read -r f; do
      [ -f "$GAMEDATA/$f" ] && printf '%s\r\n' "$f" >> "$BUILDPLUG"
    done
    [ -f "$GAMEDATA/SpeculatoresAugustiPrev.esp" ] && printf 'SpeculatoresAugustiPrev.esp\r\n' >> "$BUILDPLUG"
    (cd "$ROOT" && uv run build/gen_text.py && uv run build/gen_dialogue.py)
    # our meshes (installed now: the build reads the mesh the game will load for alternate textures)
    mkdir -p "$ROOT/meshes/out/meshes/spx/architecture/tent"
    (cd "$ROOT" && uv run build/nif_vcol.py textures/_src/meshes/architecture/legion/cl_soldierstent01.nif \
      meshes/out/meshes/spx/architecture/tent/spxtent.nif --target 0.8)
    # hand-built meshes (Sheriff Slim's badge: build/gen_badge.py)
    cp -r "$ROOT/meshes/src/spx/." "$ROOT/meshes/out/meshes/spx/"
    rm -rf "$MODDIR/meshes/spx"; mkdir -p "$MODDIR/meshes"
    cp -r "$ROOT/meshes/out/meshes/spx" "$MODDIR/meshes/"
    cp "$ROOT/build/SPXBuild.pas" "$XEDIT/Edit Scripts/SPXBuild.pas"
    # runs in the foreground: no Module Selection dialog, and xEdit exits (saving) when the script ends
    # minimized for the whole run (build/run_xedit.ps1)
    powershell -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$ROOT/build/run_xedit.ps1")"       "$(cygpath -w "$XEDIT")" "$(cygpath -w "$BUILDPLUG")" "$(cygpath -w "$ROOT/build/out/xedit.log")" SPXBuild.pas || true
    echo "xEdit finished"
    ;;
  finish)
    until [ -f "$LOG" ]; do sleep 3; done
    sleep 1
    grep -E 'ERROR|errors=' "$LOG" || true
    taskkill //IM xFOEdit.exe >/dev/null 2>&1 || true   # fallback: xEdit normally exits by itself
    while tasklist | grep -qi xFOEdit; do sleep 2; done
    rm -f "$GAMEDATA/SpeculatoresAugustiPrev.esp"
    [ -f "$GAMEDATA/SpeculatoresAugusti.esp" ] || { echo "no new plugin was saved"; exit 1; }
    # xEdit 4.1.5t extras: the master worldspace's offset table in our WRLD override, NUL-ended script source
    (cd "$ROOT" && uv run build/postsave.py "$(cygpath -w "$GAMEDATA/SpeculatoresAugusti.esp")")
    # compile changed scripts headless (replaces the GECK pass), and the terminal result scripts
    # (--embedded); writes nothing if any script fails
    GECKCMP=/d/dev/fnv/geckcmp/target/release/geckcmp.exe
    "$GECKCMP" compile "$(cygpath -w "$GAMEDATA/SpeculatoresAugusti.esp")" --scripts "$(cygpath -w "$ROOT/scripts")" \
      --tables "D:/dev/fnv/geckcmp/local/tables/all.json" --embedded || { echo "ERROR: geckcmp failed; plugin left in Data, not installed"; exit 1; }
    mkdir -p "$MODDIR"
    cp "$MODDIR/SpeculatoresAugusti.esp" "$ROOT/build/out/SpeculatoresAugusti.prev.esp" 2>/dev/null || true
    mv -f "$GAMEDATA/SpeculatoresAugusti.esp" "$MODDIR/"
    rm -rf "$MODDIR/textures/spx"
    mkdir -p "$MODDIR/textures"
    cp -r "$ROOT/textures/out/textures/spx" "$MODDIR/textures/"
    # HUD: the clean-kill dot (prefab injected by UIO, its texture generated here)
    rm -rf "$MODDIR/menus/prefabs/spx" "$MODDIR/textures/interface/spx" "$MODDIR/uio/public/SpeculatoresAugusti.txt"
    (cd "$ROOT" && uv run build/gen_cleandot.py ui/textures/interface/spx && uv run build/gen_ringicon.py ui/textures/interface/spx)
    mkdir -p "$MODDIR/menus/prefabs" "$MODDIR/textures/interface" "$MODDIR/uio/public"
    cp -r "$ROOT/ui/menus/prefabs/spx" "$MODDIR/menus/prefabs/"
    cp -r "$ROOT/ui/textures/interface/spx" "$MODDIR/textures/interface/"
    cp "$ROOT/ui/uio/public/SpeculatoresAugusti.txt" "$MODDIR/uio/public/"
    # Vesper's perch pool and the areas she stays out of (read in game with ReadArrayFromFile)
    (cd "$ROOT" && uv run --no-project --with numpy python -I build/vesper_pool.py) || { echo "ERROR: vesper_pool failed"; exit 1; }
    rm -rf "$MODDIR/config/SpeculatoresAugusti"
    mkdir -p "$MODDIR/config"
    cp -r "$ROOT/build/out/config/SpeculatoresAugusti" "$MODDIR/config/"
    # silent voice files for every new dialogue line (FormIDs come from this build)
    (cd "$ROOT" && uv run build/gen_voice.py && rm -rf voice/_out/Sound && uv run voice/gen_silence.py)
    rm -rf "$MODDIR/Sound/Voice/SpeculatoresAugusti.esp"
    if [ -d "$ROOT/voice/_out/Sound" ]; then mkdir -p "$MODDIR/Sound"; cp -r "$ROOT/voice/_out/Sound/." "$MODDIR/Sound/"; fi
    [ -f "$MODDIR/meta.ini" ] || printf '[General]\ngameName=FalloutNV\nversion=0.1\ninstalled=true\n' > "$MODDIR/meta.ini"
    # keep the Hot Reload folder current: the GECK (and the game) compile whatever .gek they find there,
    # and stale copies once overwrote new code in the plugin
    HOTRELOAD="$GAMEDATA/../Scripts/SpeculatoresAugusti.esp"; mkdir -p "$HOTRELOAD"
    cp "$ROOT"/scripts/*.gek "$HOTRELOAD/"
    echo "script and effect links:"; (cd "$ROOT" && set -o pipefail && uv run build/check_refs.py | grep -E "^(ok|FAIL)") || echo "ERROR: missing script/effect links above"
    ls -la "$MODDIR"
    ;;
  *) echo "usage: $0 launch|finish"; exit 2 ;;
esac
