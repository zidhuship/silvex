#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Test the real preset handoff in a temporary checkout without starting Wine.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
launcher="$here/Play Silvex.command"
pin=c5e5aa9f6ff596ead3bf9637c83151fe4a88ffa1
old=winmac Old=WinMac # what the first engine calls its files and settings, and what later ones did before 1.3-33
source_dir=${SVX_ROOT:-"$here/../../$Old-16GB"}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/wasd-check.XXXXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf -- "$tmp"' EXIT
export SVX_ROOT="$tmp/source"
# The stand-ins for an engine with the earlier name look only at what arrived under it. The others read SVX_ themselves.
export ENGINE_NAMES="$tmp/names"
printf '[[ "${OWN_NAMES:-0}" == 0 ]] || { for n in ${!%s_@}; do echo "$n was handed over" >&2; exit 1; done; return 0; }\nfor n in ${!SVX_@}; do unset "$n"; done\nfor n in ${!%s_@}; do export "SVX_${n#*_}=${!n}"; done\n' "$(tr a-z A-Z <<< "$old")" "$(tr a-z A-Z <<< "$old")" > "$ENGINE_NAMES"
git clone --quiet --no-hardlinks --no-checkout -- "$source_dir" "$SVX_ROOT"
git -C "$SVX_ROOT" checkout --quiet --detach "$pin"
if "$launcher" --check >/dev/null 2>&1; then
  echo 'Unpatched tree was accepted' >&2
  exit 1
fi
order=(wasd shader-progress studio metal-cache performance audio smooth)
says() { "$launcher" --check > "$tmp/said" 2>&1 || true; grep -q -- "$1" "$tmp/said" || { echo "Expected: $1" >&2; exit 1; }; }
says 'no Silvex patches yet'
for p in "${order[@]}"; do
  git -C "$SVX_ROOT" apply --check --whitespace=nowarn "$here/Patches/$p.patch"
  git -C "$SVX_ROOT" apply --whitespace=nowarn "$here/Patches/$p.patch"
  case "$p" in
    wasd) says 'Only the keyboard patch' ;;
    smooth) says 'Patch and profiles checked' ;;
    *) if "$launcher" --check >/dev/null 2>&1; then echo "Accepted without the patches after $p" >&2; exit 1; fi ;;
  esac
done
# Every patched file counts, the ones only audio.patch and smooth.patch touch too.
for f in $(git -C "$SVX_ROOT" diff --name-only) tools/macos/patches/coreaudio-output-cushion.patch tools/macos/patches/ntdll-timed-wait-yield.patch; do
  cp -p "$SVX_ROOT/$f" "$tmp/kept"
  echo >> "$SVX_ROOT/$f"
  if "$launcher" --check >/dev/null 2>&1; then echo "An edited $f was accepted" >&2; exit 1; fi
  cp -p "$tmp/kept" "$SVX_ROOT/$f"
done
# The documented way back leaves the stock source, and the patches go in again.
for p in smooth audio performance metal-cache studio shader-progress wasd; do git -C "$SVX_ROOT" apply --reverse --whitespace=nowarn "$here/Patches/$p.patch"; done
[[ -z $(git -C "$SVX_ROOT" status --porcelain) ]]
for p in "${order[@]}"; do git -C "$SVX_ROOT" apply --whitespace=nowarn "$here/Patches/$p.patch"; done
"$launcher" --check
if "$launcher" --check-runtime >/dev/null 2>&1; then
  echo 'Missing runtime was accepted' >&2
  exit 1
fi
printf 'K\n\n' | "$launcher" > "$tmp/menu"
grep -q 'W gas' "$tmp/menu"
# Check the same layouts used for a standard Terminal and a vertical recording.
/usr/bin/python3 -I -B - "$here/menu.py" <<'PY'
import runpy
import sys

menu = runpy.run_path(sys.argv[1])
for cols, rows in [(80, 24), (42, 37), (35, 18)]:
    for selected in range(6):
        width, lines = menu["layout"](cols, rows, selected, preview=True)
        assert all(sum(len(piece[0]) for piece in line) <= width for line in lines)
        frame = menu["frame"](cols, rows, selected, False, True, False)
        assert "PREVIEW" in frame and "Launch" not in frame
        for name in ("Native 40", "Smooth", "Quality", "Low Memory", "Detail"):
            assert name in frame
PY
# Replace the last build/launch step in the throwaway copy. Keep the two
# upstream preset scripts intact so the check catches unwanted overrides.
mkdir -p "$SVX_ROOT/target/wine-cx/bin" "$SVX_ROOT/target/metal/x86_64-windows"
mkdir -p "$tmp/Local Folder"
touch "$SVX_ROOT/target/metal/x86_64-windows/${old}_metal.dll" "$tmp/Local Folder/Test.exe"
printf '#!/bin/sh\nexit 99\n' > "$SVX_ROOT/target/wine-cx/bin/wine"
chmod +x "$SVX_ROOT/target/wine-cx/bin/wine"
mkdir -p "$SVX_ROOT/target/metal/x86_64-unix" "$SVX_ROOT/target/x86_64-pc-windows-gnullvm/release"
touch "$SVX_ROOT/target/metal/x86_64-unix/${old}_metal.so" "$SVX_ROOT/target/x86_64-pc-windows-gnullvm/release/$old.exe"
if "$launcher" --check-runtime >/dev/null 2>&1; then echo 'An old bridge was accepted' >&2; exit 1; fi
bridge="$SVX_ROOT/target/metal/x86_64-unix/${old}_metal.so"
printf 'silvex.samples SILVEX_BINARY_ARCHIVE' > "$bridge"
if "$launcher" --check-runtime >/dev/null 2>&1; then echo 'Wine without the audio patches was accepted' >&2; exit 1; fi
mkdir -p "$SVX_ROOT/target/wine-cx/lib/wine/x86_64-unix"
printf 'SILVEX_AUDIO_CUSHION_MS' > "$SVX_ROOT/target/wine-cx/lib/wine/x86_64-unix/winecoreaudio.so"
printf 'SILVEX_WAIT_YIELD' > "$SVX_ROOT/target/wine-cx/lib/wine/x86_64-unix/ntdll.so"
"$launcher" --check-runtime
cat > "$SVX_ROOT/tools/macos/$old.sh" <<'STUB'
#!/bin/bash
set -eu
source "$ENGINE_NAMES"
[[ "$#" == 5 && "$1" == run && "$2" == --execute && "$3" == "$SVX_GAME_DIR\\Test.exe" ]]
[[ "$4" == --console && "$5" == series-s && "$SVX_KEYMAP" == pc && -z "$SVX_KEYS" ]]
[[ "$SVX_OUTPUT" == "$SVX_OUTPUT_SIZE" && "$SILVEX_AUDIO_CUSHION_MS" == "${EXPECT_CUSHION:-60}" ]]
[[ "$SVX_AUDIO_PRIORITY$SVX_APU_ASYNC$SVX_DSP_ASYNC" == "${EXPECT_AUDIO:-111}" && -z "${SVX_AUDIO_RT:-}" ]]
[[ "$SVX_SET" == 16gb && "$SVX_OUTPUT" == "${EXPECT_OUTPUT:-1920x1080}" && "$SVX_METAL_PRESENT_FILTER" == linear ]]
if [[ "${TEST_SPEED:-0}" == 1 ]]; then
  [[ "$SVX_DRAW_SCALE" == 0.33 && "$SVX_TRAFFIC_DENSITY" == 0.15 && "$SVX_CROWD_DENSITY" == 0.15 ]]
  [[ "$SVX_METALFX_FG" == 0 && "$SILVEX_PRESENT_HZ" == 40 ]]
fi
[[ "$SILVEX_FG60" == "${EXPECT_FG60:-$SVX_METALFX_FG}" ]]
[[ -z "${SVX_KEPT_MIPS_MB:-}" && "$SILVEX_TITLE" == 'Silvex Launcher' ]]
echo "${SVX_STREAM_BUDGET:-title} ${SILVEX_PRESENT_HZ:-0}" > "$TEST_REPORT.low"
[[ "$SVX_METALFX_FG" == 0 || "$SILVEX_FG60_REAL" == "${EXPECT_REAL:-$SILVEX_FG60_REAL}" ]]
echo "$SVX_RENDER_SCALE $SVX_GRAPHICS_PRESET $SVX_FIDELITYFX_METALFX $SVX_METALFX_FG ${SVX_METALFX_SHARPNESS:-auto}" > "$TEST_REPORT"
STUB
chmod +x "$SVX_ROOT/tools/macos/$old.sh"
export TEST_REPORT="$tmp/report"
while read -r mode expected; do
  : > "$TEST_REPORT"
  EXPECT_OUTPUT=$([[ "$mode" == 4 ]] && echo 1280x720 || echo 1920x1080) "$launcher" "$mode" "$tmp/Local Folder/Test.exe" > "$tmp/out"
  [[ $(cat "$TEST_REPORT") == "$expected" ]] || { echo "Preset $mode failed" >&2; exit 1; }
done <<'CASES'
1 0.40 ultralow temporal 0 0.40
2 0.50 low temporal 1 0.35
3 0.60 cap temporal 1 0.30
4 0.60 ultralow temporal 0 0.35
5 0.66 cap temporal 1 0.30
CASES
if SILVEX_PRESENT_HZ=40 "$launcher" 1 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
printf ' SILVEX_PRESENT_HZ' >> "$bridge"
touch "$SVX_ROOT/.silvex-timing"
EXPECT_OUTPUT=1280x720 "$launcher" 4 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT.low") == '2800 30' ]]
"$launcher" 1 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT.low") == 'title 40' ]]
rm "$SVX_ROOT/.silvex-timing"
while read -r id expected; do
  EXPECT_OUTPUT=1280x720 SILVEX_SAVED_ID=1 "$launcher" "$id" "$tmp/Local Folder/Test.exe" >/dev/null
  [[ $(cat "$TEST_REPORT") == "$expected" ]] || { echo "Saved preset $id failed" >&2; exit 1; }
done <<'SAVED'
1 0.60 ultralow spatial 0 auto
4 0.80 ultralow temporal 1 0.35
5 1.00 low temporal 1 0.25
SAVED
EXPECT_OUTPUT=1280x720 TEST_SPEED=1 SILVEX_SAVED_ID=1 SILVEX_SCALE=70 SILVEX_SHARP=40 SILVEX_FG=0 SILVEX_LIGHT_WORLD=1 SILVEX_PRESENT_HZ=40 "$launcher" 3 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT") == "0.70 ultralow temporal 0 0.40" ]]
if SILVEX_PRESENT_HZ=99 "$launcher" 2 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
if "$launcher" 7 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
while read -r mode held; do
  EXPECT_OUTPUT="$mode" SILVEX_OUTPUT="$mode" SILVEX_SCALE=75 SILVEX_SHARP=8 SILVEX_FG=0 "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null
  [[ $(cat "$TEST_REPORT") == "$held cap temporal 0 0.08" ]]
done <<'SIZES'
1280x720 0.75
1664x936 0.75
1920x1080 0.66
SIZES
SILVEX_DETAIL=1 "$launcher" 2 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT") == "0.50 cap temporal 1 0.35" ]]
for ms in 5 09 201 1000 x; do
  if SILVEX_AUDIO_CUSHION_MS=$ms "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
done
EXPECT_AUDIO=000 SVX_AUDIO_PRIORITY=0 SVX_APU_ASYNC=0 SVX_DSP_ASYNC=0 "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null
EXPECT_FG60=0 SILVEX_FG60=0 "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null
EXPECT_REAL=30 SILVEX_FG60_REAL=30 "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null
for rate in 14 61 x; do
  if SILVEX_FG60_REAL=$rate "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
done
EXPECT_CUSHION=0 SILVEX_AUDIO_CUSHION_MS=0 "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null
if SILVEX_SCALE=101 "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
if SILVEX_OUTPUT=4k "$launcher" 5 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
if "$launcher" 6 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
if "$launcher" 3 "$SVX_ROOT/target/wine-cx/bin/wine" >/dev/null 2>&1; then exit 1; fi
touch "$SVX_ROOT/inside.exe"
if "$launcher" 3 "$SVX_ROOT/inside.exe" >/dev/null 2>&1; then exit 1; fi
echo 'PASS   Patch, every patched file, the way back, keyboard guide, five profiles, pacing, light traffic and input validation. No game required.'

# The 1.3 engine: its own presets, frame rates, 2x to 4x, one player, saves from the engine before it.
own=silvex
new="$tmp/Engines/Silvex-1.3"
export OWN_NAMES=1
mkdir -p "$new/tools/macos" "$new/target/release" "$new/target/metal/arm64-unix" "$new/target/metal/x86_64-unix" "$new/target/metal/x86_64-windows" "$new/target/wine-cx/bin" "$new/target/wine-cx/lib/external/D3DMetal.framework" "$new/target/x86_64-pc-windows-gnullvm/release" "$tmp/Engines/$Old-1.2/target/wineprefix-play" "$tmp/support"
touch "$new/.$own-root" "$new/.silvex-next" "$new/.silvex-prebuilt" "$new/target/metal/arm64-unix/${own}_metal.dylib" "$new/target/metal/x86_64-windows/${own}_metal.dll" "$new/target/x86_64-pc-windows-gnullvm/release/$own.exe"
printf '#!/bin/sh\nexit 99\n' | tee "$new/target/wine-cx/bin/wine" > "$new/target/release/$own"
cat > "$new/tools/macos/saves-folder.sh" <<'STUB'
#!/bin/bash
source "$ENGINE_NAMES"
echo "$WINEPREFIX" > "$TEST_REPORT.saves"; [[ "$SVX_EARLIER_NAME" == win"mac" ]]
mkdir -p "$SVX_SUPPORT_DIR/Saves"
echo "$SVX_SUPPORT_DIR/Saves"
STUB
cat > "$new/tools/macos/repro-native.sh" <<'STUB'
#!/bin/bash
set -eu
source "$ENGINE_NAMES"
if [[ "${SVX_PREWARM:-}" == pipelines ]]; then echo x >> "$TEST_REPORT.every"; echo 'a.rpf: 1 of 4 containers (25%), 1 s; all files so far: 0 cached'; echo 'a.rpf: 3 of 9 pipelines to make (33%), 1 s'; echo 'b.rpf: 1 of 2 containers (50%), 2 s; all files so far: 1 cached'; exit "${TEST_EVERY:-0}"; fi
if [[ "${SVX_PREWARM:-}" == recent ]]; then echo ready > "$TEST_REPORT.recent"; exit 1; fi
[[ "$#" == 1 && "$1" == */Test.exe && "$SVX_ONE_PAD$SVX_APP" == 11 && "$SVX_APP_NAME" == 'Silvex Launcher' && "$SILVEX_TITLE" == 'Silvex Launcher' ]]
[[ "$RAYS$SVX_GPU$SVX_SET$SVX_CONSOLE" == "${EXPECT_RAYS:-0}metal16gbseries-s" && -z "$SVX_KEYS" && "$SVX_AUDIO_CUSHION_MS$SILVEX_AUDIO_CUSHION_MS" == 6060 ]]
echo "$SVX_OUTPUT ${SVX_UPSCALER_MODE:-${SVX_RENDER_SCALE}} $SVX_METALFX_FG $SVX_FG_MULTIPLIER $SVX_DRAW_SCALE ${SVX_FRAME_RATE:-none}${SVX_FRAME_RATE_START:+ start $SVX_FRAME_RATE_START}" > "$TEST_REPORT"
[[ "$SVX_METALFX_TEMPORAL_CLAMP" == 1 ]]
[[ "$SVX_MOTION_BLUR$SVX_AIM_VIGNETTE" == "${EXPECT_BLUR:-00}" ]]
echo "${SVX_METAL_DRAWABLE:-panel}" > "$TEST_REPORT.screen"
echo "${SVX_METAL_PRESENT_FILTER:-none} ${SVX_FSR4:-0}" > "$TEST_REPORT.scaling"
echo "$SILVEX_UPSCALER $SILVEX_CAS ${SVX_RENDER_SCALE:-}" > "$TEST_REPORT.upscaler"
printf '%s\n' "${SVX_MODS_DIR:-none} ${SVX_MODS:-none} ${SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD:-0} ${SVX_FG_TARGET:-0} ${SVX_FG_TEXT:-0} ${SVX_HOT_CODE:-0}${SVX_METAL_THREAD_PRIORITY:-0} ${SVX_ESC_MOUSE:-0} ${MTL_HUD_ENABLED:-0}" > "$TEST_REPORT.mods"
echo "${SVX_WATER_WAVES:-0} ${SVX_WATER_TESSELLATION:-0} $SVX_DRAW_SCALE $SVX_TRAFFIC_DENSITY $SVX_CROWD_DENSITY" > "$TEST_REPORT.world"
echo "${SVX_TEXTURE_BACK:-none}" > "$TEST_REPORT.water"
echo "${SVX_MIXER_FILTER:-0}${SVX_PATH_TABLE:-0}${SVX_MTL4_CLAMP_BARRIER:-0} ${SVX_THREAD_ORDER:-none}" > "$TEST_REPORT.savings"
echo "$SVX_METALFX_FG_SETTLE$SVX_METALFX_FG_PROJECT${SVX_METALFX_FG_FLOW_DIV:--} ${SVX_METALFX_CALM:-0}${SVX_METALFX_CALM_EDGES:-0}${SVX_METALFX_RIM:-0} ${SVX_AMBIENT_NOISE_MOVES:-0}${SVX_METAL_AMBIENT_SMOOTH:-0}${SVX_METALFX_SOFT_LIGHT:-0} ${SVX_GLASS_SMOOTH:-1} $SVX_DEPTH_OF_FIELD$SVX_VIGNETTE$SVX_DARK_EDGES$SVX_HEAT_HAZE ${SVX_TREE_QUALITY:-0}${SVX_LIGHTING_QUALITY:-0} $SVX_MTL4_PRESENT_WHEN_DONE" > "$TEST_REPORT.look"
STUB
chmod +x "$new"/tools/macos/*.sh "$new/target/wine-cx/bin/wine" "$new/target/release/$own"
next() { SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 "$launcher" "$@"; }
if SVX_ROOT="$new" "$launcher" --check-runtime >/dev/null 2>&1; then echo 'Bridge without frame samples accepted' >&2; exit 1; fi
printf 'SILVEX_SHADER_STATUS' > "$new/target/metal/x86_64-unix/${own}_metal.so"
SVX_ROOT="$new" "$launcher" --check-runtime >/dev/null
SVX_ROOT="$new" "$launcher" --check >/dev/null
while read -r id rate fg times expected; do
  SILVEX_PRESENT_HZ=$rate SILVEX_FG=$fg SILVEX_FG_MULTIPLIER=$times next "$id" "$tmp/Local Folder/Test.exe" >/dev/null
  [[ $(cat "$TEST_REPORT") == "$expected" ]] || { echo "New engine preset $id failed: $(cat "$TEST_REPORT")" >&2; exit 1; }
done <<'NEW'
6 40 0 2 1920x1080 0.40 0 2 0.50 40
6 40 1 3 1920x1080 45% 1 3 0.50 40
7 24 1 2 1920x1080 45% 1 2 0.50 24 start 30
7 20 1 4 1920x1080 45% 1 4 0.50 20 start 30
8 30 1 3 1920x1080 60% 1 3 0.70 30
9 60 1 2 1920x1080 66% 1 2 1.00 60
4 30 1 2 1280x720 0.80 1 2 0.70 30
5 30 1 2 1280x720 1.00 1 2 0.70 30
10 0 0 2 1280x720 60% 0 2 0.40 30
10 40 0 2 1280x720 60% 0 2 0.40 40
NEW
[[ $(cat "$TEST_REPORT.saves") == "$tmp/Engines/$Old-1.2/target/wineprefix-play" && $(cat "$TEST_REPORT.recent") == ready && ! -e "$tmp/support/Saves/controls.ini" ]]
# The saves of a folder chosen in an earlier version come in as well, when it is still there.
mkdir -p "$tmp/Old Folder/target/wineprefix-play"
SILVEX_OLD_ENGINE="$tmp/Old Folder" next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.saves") == "$tmp/Old Folder/target/wineprefix-play" ]]
SILVEX_OLD_ENGINE="$tmp/Gone" next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.saves") == *"/$Old-1.2/target/wineprefix-play" ]]
# Every shader is made once for each engine, with its progress told. One that failed is tried again, and the game starts either way.
every() { TEST_EVERY=$1 SILVEX_FREE_KB=${2:-9000000} SILVEX_PREPARE=all SVX_METAL_CACHE="$tmp/Metal Cache" next 7 "$tmp/Local Folder/Test.exe"; }
/bin/rm -f "$TEST_REPORT.every"; printf 1.3-8 > "$new/.silvex-prebuilt"
every 0 7000000 > "$tmp/every.txt"; grep -q "^Less than 8 GB is free" "$tmp/every.txt"; [[ ! -e "$TEST_REPORT.every" ]]
every 1 > "$tmp/every.txt"; [[ $(grep '^SILVEX_PREPARING' "$tmp/every.txt" | head -4 | tr '\n' ,) == 'SILVEX_PREPARING 0 1,SILVEX_PREPARING 100 1000,SILVEX_PREPARING 599 1000,SILVEX_PREPARING 1 1,' ]]; grep -qx 'SILVEX_PREPARING 1 1' "$tmp/every.txt"
every 0 >/dev/null; every 0 > "$tmp/every.txt"
[[ $(grep -c x "$TEST_REPORT.every") == 2 && -e "$tmp/Metal Cache/.every-shader-1.3-8" ]] && ! grep -q PREPARING "$tmp/every.txt"
# Ray tracing is opt-in and has shaders of its own, made once beside the others.
EXPECT_RAYS=1 SILVEX_RAYS=1 every 0 >/dev/null; EXPECT_RAYS=1 SILVEX_RAYS=1 every 0 >/dev/null; every 0 >/dev/null
[[ $(grep -c x "$TEST_REPORT.every") == 3 && -e "$tmp/Metal Cache/.every-shader-1.3-8-rays" ]]
# Savings without a change to the picture are on, and the order of the threads follows the number of fast cores.
for set in '4 111 1' '6 111 none' '4 000 0'; do
  read -r cores on turn <<< "$set"; extra=(); [[ "$on" == 111 ]] || extra=(SVX_MIXER_FILTER=0 SVX_PATH_TABLE=0 SVX_MTL4_CLAMP_BARRIER=0 SVX_THREAD_ORDER=0)
  env SILVEX_FAST_CORES="$cores" SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 ${extra[@]+"${extra[@]}"} "$launcher" 7 "$tmp/Local Folder/Test.exe" >/dev/null
  [[ $(cat "$TEST_REPORT.savings") == "$on $turn" ]] || { echo "Savings: $set" >&2; exit 1; }
done
EXPECT_BLUR=11 SILVEX_MOTION_BLUR=1 SILVEX_AIM_SHADE=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null
/bin/rm -f "$new/.silvex-prebuilt"
for bad in SILVEX_SCREEN_SCALE=2 SILVEX_PRESENT_HZ=35 SILVEX_FG=2 SILVEX_SCALE=101 SILVEX_OUTPUT=4k; do
  if env "$bad" SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 "$launcher" 7 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then echo "$bad accepted" >&2; exit 1; fi
done
[[ $(cat "$TEST_REPORT.screen") == panel ]]
SILVEX_SCREEN_SCALE=0 next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT.screen") == game ]]
# The last step to the screen, and FSR 4 only where the player built it.
# Mods come from their own folder and only when asked for, Steam's pad is let in, and text stays whole in made frames.
SVX_MODS=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.mods") == 'none none 1 0 1 00 1 0' ]]
mkdir -p "$tmp/My Mods/On"
SILVEX_METAL_HUD=1 SILVEX_MODS="$tmp/My Mods/On" SVX_FG_TARGET=40 next 7 "$tmp/Local Folder/Test.exe" > "$tmp/mods.txt"
grep -q 'Mods on' "$tmp/mods.txt"; [[ $(cat "$TEST_REPORT.mods") == "Z:${tmp//\//\\}\\My Mods\\On none 1 40 1 11 1 1" ]]
for way in edge metalfx linear; do SILVEX_SCALING=$way next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.scaling") == "$way 0" ]]; done
next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.upscaler") == 'metalfx 0 0.50' ]]
SILVEX_UPSCALER=fsr3 SILVEX_CAS=1 SILVEX_SCALE=33 SILVEX_FG_MULTIPLIER=2 next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.upscaler") == 'fsr3 1 0.33' ]]
SILVEX_FSR4=1 next 7 "$tmp/Local Folder/Test.exe" > "$tmp/fsr.txt"; grep -q 'FSR 4 is not installed' "$tmp/fsr.txt"; [[ $(cat "$TEST_REPORT.scaling") == "edge 0" ]]
mkdir -p "$new/target/metal-fsr4/x86_64-unix"; echo x | tee "$new/target/metal-fsr4/fsr4-root" > "$new/target/metal-fsr4/x86_64-unix/${own}_metal.so"
SILVEX_FSR4=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null; [[ $(cat "$TEST_REPORT.scaling") == "edge 1" ]]
rm -r "$new/target/metal-fsr4"
# Water and world: the preset's own, then the player's.
while read -r id set expected; do
  env ${set//,/ } SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 "$launcher" "$id" "$tmp/Local Folder/Test.exe" >/dev/null
  [[ $(cat "$TEST_REPORT.world") == "$expected" ]] || { echo "World settings $id $set failed: $(cat "$TEST_REPORT.world")" >&2; exit 1; }
done <<'WORLD'
7 A=1 0 0 0.50 0.35 0.35
8 A=1 0 0 0.70 0.50 0.50
9 A=1 0 0 1.00 0.50 0.50
9 SILVEX_WATER=1 2 1 1.00 0.50 0.50
7 SILVEX_WATER=2,SILVEX_DRAW=120,SILVEX_TRAFFIC=0,SILVEX_CROWD=5 3 2 1.20 0.00 0.05
7 SILVEX_LIGHT_WORLD=1,SILVEX_CROWD=100 0 0 0.40 0.20 1.00
WORLD
for bad in SILVEX_WATER=3 SILVEX_DRAW=10 SILVEX_DRAW=151 SILVEX_TRAFFIC=x SILVEX_CROWD=-1 SILVEX_CROWD=050; do
  if env "$bad" SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 "$launcher" 7 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then echo "$bad accepted" >&2; exit 1; fi
done
# How frames are made, the picture fixes, the screen effects and the richer levels.
while read -r set expected; do
  env ${set//,/ } SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 "$launcher" 7 "$tmp/Local Folder/Test.exe" >/dev/null
  [[ $(cat "$TEST_REPORT.look") == "$expected" ]] || { echo "Picture settings $set failed: $(cat "$TEST_REPORT.look")" >&2; exit 1; }
done <<'LOOK'
A=1 112 000 000 1 1111 00 1
SILVEX_STEADY_EDGES=1,SILVEX_SMOOTH_LIGHT=1,SILVEX_SMOOTH_GLASS=1 112 0.811 111 5 1111 00 1
SILVEX_FG_METHOD=fast,SILVEX_STEADY_EDGES=1 114 0.811 000 1 1111 00 1
SILVEX_FG_METHOD=motion,SILVEX_SMOOTH_LIGHT=1 01- 000 111 1 1111 00 1
SILVEX_FG_METHOD=metalfx,SILVEX_SMOOTH_GLASS=1 00- 000 000 5 1111 00 1
SILVEX_SCREEN_BLUR=0,SILVEX_DARK_CORNERS=0,SILVEX_HEAT_HAZE=0,SILVEX_PLANTS=1,SILVEX_LIGHTING=1 112 000 000 1 0000 12 1
LOOK
for bad in SILVEX_UPSCALER=dlss SILVEX_CAS=2 SILVEX_SCALE=32 SVX_FG_AHEAD=2 SILVEX_METAL_HUD=2 SILVEX_MODS=/no/such/folder SILVEX_MODS=mods SVX_FG_TARGET=33 SILVEX_SCALING=nearest SILVEX_FSR4=2 SILVEX_RAYS=2 SILVEX_RAYS=on SILVEX_MOTION_BLUR=2 SILVEX_AIM_SHADE=x SILVEX_FG_METHOD=x SILVEX_STEADY_EDGES=2 SILVEX_HEAT_HAZE=on SILVEX_PLANTS=2 SILVEX_LIGHTING=9; do
  if env "$bad" SVX_SUPPORT_DIR="$tmp/support" SVX_ROOT="$new" SILVEX_SAVED_ID=1 "$launcher" 7 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then echo "$bad accepted" >&2; exit 1; fi
done
[[ $(tr ',' '\n' < "$TEST_REPORT.water" | wc -l) -eq 9 ]]
printf 1.3-1 > "$new/.silvex-prebuilt"
next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT.water") == none ]]
: > "$new/.silvex-prebuilt"
if SILVEX_FG=1 SILVEX_FG_MULTIPLIER=5 next 7 "$tmp/Local Folder/Test.exe" >/dev/null 2>&1; then exit 1; fi
echo 'walk = G' > "$tmp/support/Saves/controls.ini"
SILVEX_BUTTONS=BAXYLR next 7 "$tmp/Local Folder/Test.exe" >/dev/null
SILVEX_BUTTONS=BAXYLR next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(grep -c '^pad_b = A$' "$tmp/support/Saves/controls.ini") == 1 && $(grep -c '^pad_a = B$' "$tmp/support/Saves/controls.ini") == 1 ]]
SILVEX_BUTTONS=ABXYLR next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$tmp/support/Saves/controls.ini") == 'walk = G' ]]
# I J K L as the right stick: one block that turns the mouse off for planes, written once and gone again with the rest kept.
printf 'walk = G\nflight_mouse = 1\n' > "$tmp/support/Saves/controls.ini"
SILVEX_LOOK_KEYS=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null
SILVEX_LOOK_KEYS=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$tmp/support/Saves/controls.ini") == $'walk = G\nflight_mouse = 1\n; Silvex look keys\nflight_mouse = 0\n; Silvex look keys end' ]]
next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$tmp/support/Saves/controls.ini") == $'walk = G\nflight_mouse = 1' ]]
# An engine that takes the keys beside the mouse needs no block, and the block of an earlier start goes.
SILVEX_LOOK_KEYS=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null; grep -qx 'flight_mouse = 0' "$tmp/support/Saves/controls.ini"
printf 'SILVEX_LOOK_BESIDE_MOUSE' > "$new/target/x86_64-pc-windows-gnullvm/release/$own.exe"
SILVEX_LOOK_KEYS=1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$tmp/support/Saves/controls.ini") == $'walk = G\nflight_mouse = 1' ]]
: > "$new/target/x86_64-pc-windows-gnullvm/release/$own.exe"
# The keys by their place: AZERTY and back, the player's own keys kept, also one the game wrote into Silvex's part.
mkdir -p "$new/crates/test-hle/src/modules"; ini="$tmp/support/Saves/controls.ini"; azerty=QBCDEFGHIJKLMNOPARSTUVZXYW
printf '%s\n' '; Defaults' 'move_up = W' 'move_left = A' 'move_down = S' 'walk = G' 'cover = Q, MOUSE5' 'sprint = SPACE' 'pad_a = A' > "$new/crates/test-hle/src/modules/controls-defaults.txt"
keys() { SILVEX_LAYOUT=$1 next 7 "$tmp/Local Folder/Test.exe" >/dev/null; }
echo 'walk = W' > "$ini"
keys "$azerty"; cp "$ini" "$tmp/azerty.ini"; keys "$azerty"; cmp "$ini" "$tmp/azerty.ini"
[[ $(cat "$ini") == "walk = W
; Silvex layout $azerty
cover = A, MOUSE5
move_left = Q
move_up = Z
; Silvex layout end" ]]
sed -i '' 's/^move_up = Z/move_up = T/;s/^move_left = Q/; move_left = Q/' "$ini"
keys "$azerty"; grep -qx 'move_up = T' "$ini"; grep -qx 'move_left = Q' "$ini"
SILVEX_BUTTONS=BAXYLR keys "$azerty"; grep -qx 'pad_b = A' "$ini"; grep -qx 'move_left = Q' "$ini"
keys NOTALAYOUT
[[ $(cat "$ini") == $'walk = W\nmove_up = T' ]]
rm "$ini"; keys ''; [[ ! -e "$ini" ]]; keys "$azerty"; grep -qx 'move_up = Z' "$ini"; rm "$ini"
rm -r "$new/crates/test-hle"
# The same engine before it was renamed: its programs are found, and its settings arrive under the earlier name.
for f in "$new/target/metal/arm64-unix/${own}_metal.dylib" "$new/target/metal/x86_64-windows/${own}_metal.dll" "$new/target/metal/x86_64-unix/${own}_metal.so" "$new/target/x86_64-pc-windows-gnullvm/release/$own.exe" "$new/target/release/$own"; do mv "$f" "$(dirname "$f")/$(basename "$f" | sed "s/$own/$old/")"; done
mv "$new" "$tmp/Engines/$Old-1.3"; new="$tmp/Engines/$Old-1.3"; export OWN_NAMES=0
SVX_ROOT="$new" "$launcher" --check-runtime >/dev/null
SILVEX_PRESENT_HZ=30 SILVEX_FG=1 SILVEX_FG_MULTIPLIER=3 next 8 "$tmp/Local Folder/Test.exe" >/dev/null
[[ $(cat "$TEST_REPORT") == '1920x1080 60% 1 3 0.70 30' ]]
echo 'PASS   New engine: presets, frame rates, 2x to 4x frame generation, saves, water, world, picture fixes and pad buttons.'

# Use the exact pin over a local file transport, an isolated HOME and no Wine.
# --prepare fetches and verifies sources without installing dependencies.
export HOME="$tmp/installer-home"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.file://$(cd "$source_dir" && pwd -P).insteadOf"
export GIT_CONFIG_VALUE_0=$(grep -oE 'https://[^ ]+\.git' "$here/install.zsh")
install="$here/install.zsh"
managed="$HOME/Library/Application Support/Silvex/Engines/$Old-1.2"
"$install" --prepare
"$install" --prepare
test -f "$managed/.silvex-managed"
test ! -f "$managed/.silvex-ready"
SVX_ROOT="$managed" "$launcher" --check >/dev/null
# An edited engine is never overwritten.
echo >> "$managed/crates/$old-hle/src/modules/apu.rs"
if "$install" --prepare >/dev/null 2>&1; then echo 'An edited engine was accepted' >&2; exit 1; fi
sed -i '' '$d' "$managed/crates/$old-hle/src/modules/apu.rs"
"$install" --prepare >/dev/null
# Engines from the published releases are updated in place, whichever patch they stopped at.
if git -C "$here" rev-parse -q --verify 'v1.0.1^{commit}' >/dev/null 2>&1; then
  mkdir "$tmp/published"
  for p in "${order[@]}"; do git -C "$here" show "v1.0.1:$p.patch" > "$tmp/published/$p.patch"; done
  mkdir -p "$managed/target/wineprefix-play"
  echo saved > "$managed/target/wineprefix-play/original"
  for last in shader-progress studio metal-cache performance audio smooth; do
    for p in smooth audio performance metal-cache studio shader-progress wasd; do git -C "$managed" apply --reverse --whitespace=nowarn "$here/Patches/$p.patch"; done
    for p in "${order[@]}"; do git -C "$managed" apply --whitespace=nowarn "$tmp/published/$p.patch"; [[ "$p" != "$last" ]] || break; done
    if [[ "$last" == studio ]]; then
      if SVX_ROOT="$managed" "$launcher" --check >/dev/null 2>&1; then echo '2.0.0 Metal bridge accepted without update' >&2; exit 1; fi
    else SVX_ROOT="$managed" "$launcher" --check >/dev/null; fi
    "$install" --prepare | grep 'Updating the engine source' >/dev/null
    SVX_ROOT="$managed" "$launcher" --check | grep '^Patch and profiles checked' >/dev/null
  done
  test "$(cat "$managed/target/wineprefix-play/original")" = saved
  echo 'PASS   Engines from published releases update in place, and saves stay.'
fi
mkdir -p "$managed/target/metal/x86_64-unix" "$managed/target/metal/x86_64-windows" "$managed/target/wine-cx/bin" "$managed/target/x86_64-pc-windows-gnullvm/release"
cp "$SVX_ROOT/target/wine-cx/bin/wine" "$managed/target/wine-cx/bin/wine"
touch "$managed/target/metal/x86_64-unix/${old}_metal.so" "$managed/target/metal/x86_64-windows/${old}_metal.dll" "$managed/target/x86_64-pc-windows-gnullvm/release/$old.exe"
if SVX_ROOT="$managed" "$launcher" --check-runtime >/dev/null 2>&1; then
  echo "Outdated compiled bridge accepted" >&2
  exit 1
fi
printf 'SILVEX_BINARY_ARCHIVE silvex.samples' > "$managed/target/metal/x86_64-unix/${old}_metal.so"
cp -R "$SVX_ROOT/target/wine-cx/lib" "$managed/target/wine-cx/"
SVX_ROOT="$managed" "$launcher" --check-runtime >/dev/null
echo "PASS   An edited engine is left alone, and an old compiled bridge is detected."
printf '\n# edited locally\n' >> "$managed/setup.sh"
if "$install" --prepare >/dev/null 2>&1; then
  echo 'Local setup changes were accepted' >&2
  exit 1
fi
grep -q 'edited locally' "$managed/setup.sh"
for p in smooth audio performance metal-cache studio shader-progress wasd; do git -C "$SVX_ROOT" apply --reverse --whitespace=nowarn "$here/Patches/$p.patch"; done
git -C "$SVX_ROOT" apply "$here/Patches/wasd-v1.1.patch"
"$launcher" --check-runtime
if SILVEX_FULLSCREEN=1 "$launcher" --check-runtime >/dev/null 2>&1; then
  echo 'Fullscreen enabled on an old patch' >&2
  exit 1
fi
echo 'PASS   Fresh setup, retry, source change detection and legacy fallback.'
