#!/bin/zsh -f
# SPDX-License-Identifier: GPL-3.0-or-later
# Portable launcher for a separately installed, patched engine.
set -eu
setopt pipefail
umask 077
here=${0:A:h}
[[ -f "$here/stack.zsh" ]] || { print -ru2 -- 'stack.zsh is missing. Download Silvex again and keep its files together.'; exit 1 }
source "$here/stack.zsh"
take_names
engine=${SVX_ROOT:-"$here/../../$old_folder-16GB"}
engine=${engine:A}
names_of "$engine"
next=0
[[ ! -f "$engine/.silvex-next" ]] || next=1
base=$stack_base
export PATH="/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:$PATH"

# Steam Link shows the controller of a phone, TV or handheld as a 360 pad made by Steam. SDL, which reads the pads,
# leaves that one out unless it is told not to.
export SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD=1

fail() { print -ru2 -- "$*"; exit 1; }

controls() {
  cat <<'KEYS'

  CAR / BOAT     F enter or exit   W gas   S brake / reverse   A D steer
                 E horn            Q RB    Space X
  ON FOOT        WASD move         Shift sprint   Space jump   V camera
  PROMPTS        Return = A        B X Y match   U = LT   O = RT
  CAMERA         Trackpad or I J K L          Fn + F8 releases the pointer
  SETTINGS       Fn + F10          Esc pause     Fn + F11 fullscreen (v1.2)

  BOAT           H enables DRIVE   G toggles DRIVE / WALK (H needs v1.2)
  DRIVE appears at the top in vehicle mode. Release W before you press F.
  If the mode is wrong, release W and S, then tap G to switch controls only.
  Y sends the controller button without changing modes.

  To get into a car, press F, then hold W.
  On foot while it still says DRIVE, press G.

KEYS
}

controls_next() {
  cat <<'KEYS'

  ON FOOT        WASD move         Shift sprint    Space jump      Ctrl crouch
                 Right click aim   Left click fire Q cover         E interact
                 Tab weapons       B melee         F enter vehicle
  DRIVING        W gas             S brake         A D steer       Space handbrake
                 N horn            Z radio         H headlights    F exit
  PHONE, MENU    Arrows            Return accept   Backspace back  Esc pause
  SETTINGS       Fn + F10          Esc or Fn + F6 shows the pointer

KEYS
}

# The game sets a fixed amount of memory aside for the pictures it renders into. Past about 1280 x 720 rendered, or
# 1184 x 672 with Ultra water, they do not fit and the game stops itself while it starts.
# most_scale <output> <water> prints the most percent that fits.
most_scale() {
  case "$1" in
    1920x1080|1728x1080) if (( $2 == 2 )); then print 62; else print 66; fi ;;
    1664x936) if (( $2 == 2 )); then print 71; else print 76; fi ;;
    # The large profile sets more aside: up to 2560 x 1440 (or 2560 x 1080 ultrawide) rendered.
    2560x1440|2560x1080) print 100 ;;
    3440x1440) print 75 ;;
    3840x2160) print 66 ;;
    *) if (( $2 == 2 )); then print 92; else print 100; fi ;;
  esac
}

preset() {
  local most choice=$1 scale quality=ultralow fx=spatial fg=0 draw=0.40 skip=1 hd=0
  unset SVX_METALFX_SHARPNESS
  case "$choice" in
    1) scale=0.60 ;;
    2) scale=0.40 ;;
    3) scale=0.60; fx=temporal; fg=1 ;;
    4) scale=0.80; fx=temporal; fg=1; export SVX_METALFX_SHARPNESS=0.35 ;;
    5) scale=1.00; fx=temporal; fg=1; quality=low; draw=0.50; skip=0
       export SVX_METALFX_SHARPNESS=0.25 ;;
    # 1080p output. 1 to 5 are the 720p presets of earlier versions.
    6) scale=0.40; fx=temporal; fg=0; draw=0.33; hd=1; export SVX_METALFX_SHARPNESS=0.40
       export SILVEX_LIGHT_WORLD="${SILVEX_LIGHT_WORLD:-1}" ;;
    7) scale=0.50; fx=temporal; fg=1; hd=1; quality=low; draw=0.50; export SVX_METALFX_SHARPNESS=0.35 ;;
    8) scale=0.60; fx=temporal; fg=1; hd=1; quality=cap; draw=0.70; skip=0; export SVX_METALFX_SHARPNESS=0.30 ;;
    9) scale=0.66; fx=temporal; fg=1; hd=1; quality=cap; draw=0.70; skip=0; export SVX_METALFX_SHARPNESS=0.30 ;;
    # Low Memory: a 720p picture, no generated frames, and the game keeps fewer textures itself.
    10) scale=0.60; fx=temporal; fg=0; draw=0.33; export SVX_METALFX_SHARPNESS=0.35
        export SILVEX_LIGHT_WORLD="${SILVEX_LIGHT_WORLD:-1}" SVX_STREAM_BUDGET="${SVX_STREAM_BUDGET:-2800}"
        if [[ -f "$engine/.silvex-timing" && "${SILVEX_PRESENT_HZ:-0}" == 0 ]]; then export SILVEX_PRESENT_HZ=30; fi ;;
    *) fail 'Choose a preset from 1 to 10.' ;;
  esac
  local output=1280x720
  (( ! hd )) || output=1920x1080
  case "${SILVEX_OUTPUT:-$output}" in
    1280x720|1664x936|1920x1080) output="${SILVEX_OUTPUT:-$output}" ;;
    *) fail 'Unsupported display size.' ;;
  esac
  if [[ -n "${SILVEX_SCALE:-}" ]]; then
    [[ "$SILVEX_SCALE" == 3[3-9] || "$SILVEX_SCALE" == [4-9][0-9] || "$SILVEX_SCALE" == 100 ]] || fail 'Invalid render scale.'
    most=$(most_scale "$output" 0); if (( SILVEX_SCALE < most )); then most=$SILVEX_SCALE; fi
    printf -v scale '%d.%02d' $(( most / 100 )) $(( most % 100 ))
  fi
  if [[ "$fx" == temporal ]]; then
    case "${SILVEX_FG:-$fg}" in 0|1) fg="${SILVEX_FG:-$fg}" ;; *) fail 'Invalid frame generation option.' ;; esac
    if [[ -n "${SILVEX_SHARP:-}" ]]; then
      [[ "$SILVEX_SHARP" == [0-9] || "$SILVEX_SHARP" == [1-9][0-9] || "$SILVEX_SHARP" == 100 ]] || fail 'Invalid sharpness.'
      printf -v SVX_METALFX_SHARPNESS '%d.%02d' $(( SILVEX_SHARP / 100 )) $(( SILVEX_SHARP % 100 ))
      export SVX_METALFX_SHARPNESS
    fi
  fi
  if [[ "${SILVEX_DETAIL:-0}" == 1 ]]; then
    quality=cap; draw=0.70; skip=0
  fi
  # Hardware ray tracing. Off unless the player turns it on: it takes more graphics time and memory, and shaders of its own.
  [[ "${SILVEX_RAYS:-0}" == [01] ]] || fail 'Invalid ray tracing option.'
  export SVX_SET=16gb SVX_CONSOLE=series-s SVX_GPU=metal RAYS="${SILVEX_RAYS:-0}"
  export SVX_KEYMAP=pc SVX_HOST_KEYS=1 SVX_KEYS='' SVX_INPUT_WATCH=0
  export SVX_OUTPUT="$output" SVX_OUTPUT_SIZE="$output" SVX_RENDER_SCALE="$scale"
  export SVX_GRAPHICS_PRESET="$quality" SVX_SKIP_PROBE_RESOLVE="$skip"
  export SVX_DRAW_SCALE="$draw" SVX_TRAFFIC_DENSITY=0.25 SVX_CROWD_DENSITY=0.20
  case "${SILVEX_LIGHT_WORLD:-0}" in
    0) ;;
    1) export SVX_DRAW_SCALE=0.33 SVX_TRAFFIC_DENSITY=0.15 SVX_CROWD_DENSITY=0.15 ;;
    *) fail 'Invalid world detail setting.' ;;
  esac
  case "${SILVEX_PRESENT_HZ:-0}" in
    0|30|40) ;;
    # Older engines only pace 30 and 40. Their frame generation takes a rate of its own.
    20|24) if [[ "$fg" == 1 ]]; then export SILVEX_FG60_REAL="${SILVEX_FG60_REAL:-$SILVEX_PRESENT_HZ}"; fi
           export SILVEX_PRESENT_HZ=30 ;;
    60) export SILVEX_PRESENT_HZ=0 ;;
    *) fail 'Invalid pacing target.' ;;
  esac
  if [[ "$fg" == 1 ]]; then export SILVEX_PRESENT_HZ=0; fi
  export SVX_FIDELITYFX_METALFX="$fx" SVX_METALFX_FG="$fg" SVX_METALFX_FG_CLEAN=1
  # Frame generation on its own 60 Hz display thread. A MacBook Air has no fan: at full speed it
  # overheats within minutes, then the game lags and the sound breaks, so the real rate is held to
  # one it can keep. SILVEX_FG60=0 is the earlier frame generation, SILVEX_FG60_REAL=0 no limit.
  if [[ "$fg" == 1 ]]; then
    export SILVEX_FG60="${SILVEX_FG60:-1}"
    if [[ -z "${SILVEX_FG60_REAL:-}" ]]; then
      case "$(/usr/sbin/system_profiler SPHardwareDataType 2>/dev/null)" in
        *'Model Name: MacBook Air'*) SILVEX_FG60_REAL=16 ;;
        *) SILVEX_FG60_REAL=0 ;;
      esac
    fi
    [[ "$SILVEX_FG60" == [01] ]] || fail 'Invalid display thread option.'
    [[ "$SILVEX_FG60_REAL" == 0 || "$SILVEX_FG60_REAL" == 1[5-9] || "$SILVEX_FG60_REAL" == [2-5][0-9] || "$SILVEX_FG60_REAL" == 60 ]] ||
      fail 'Invalid real frame rate.'
    export SILVEX_FG60_REAL
  else
    export SILVEX_FG60=0
  fi
  export SVX_METAL_PRESENT_FILTER=linear SVX_METAL_RETINA=0 SVX_METAL_TEX_MIP_DROP=0
  # Sound kept queued by the patched CoreAudio driver. 0 is Wine's own timing.
  local cushion=${SILVEX_AUDIO_CUSHION_MS:-60}
  [[ "$cushion" == 0 || "$cushion" == [1-9][0-9] || "$cushion" == 1[0-9][0-9] || "$cushion" == 200 ]] || fail 'Invalid audio buffer.'
  export SILVEX_AUDIO_CUSHION_MS="$cushion"
  # The game mixes sound on one thread that needs a block every 5.3 ms. Keep it
  # ahead of streaming threads and decode on others. 0 turns each one off.
  export SVX_AUDIO_PRIORITY="${SVX_AUDIO_PRIORITY:-1}" SVX_APU_ASYNC="${SVX_APU_ASYNC:-1}" SVX_DSP_ASYNC="${SVX_DSP_ASYNC:-1}"
  # The window's picture is drawn at the output's own width, not at the display's points.
  if [[ "$output" == 1920x1080 ]]; then export SILVEX_DRAWABLE_WIDTH=1920; else unset SILVEX_DRAWABLE_WIDTH; fi
  export SILVEX_TITLE='Silvex Launcher'
  # The borderless window of earlier engines does not count as full screen for macOS. Use its own where the
  # engine has it. Game Mode also needs an app macOS knows as a game, or Xcode's gamepolicyctl (below).
  if [[ "${SILVEX_FULLSCREEN:-0}" == 1 ]] &&
     LC_ALL=C /usr/bin/grep -aqF 'SILVEX_GAME_MODE' "$engine/target/metal/x86_64-unix/${file_name}_metal.so" 2>/dev/null; then
    export SILVEX_GAME_MODE=1 SILVEX_FULLSCREEN=0
  fi
  # Old texture levels stay at the 320 MB of the engine's own 16gb set. At 0, this engine reads them again and gets slower.
  export SVX_METAL_GOVERNOR=1 SVX_METAL_FPS_OVERLAY="${SVX_METAL_FPS_OVERLAY:-1}"
  print -r -- "$choice  output=$output  scale=$scale  $quality  $fx  FG=$fg  sharpness=${SVX_METALFX_SHARPNESS:-auto}"
}

# The 1.3 engine draws the game's own standard picture, so a preset only chooses how many
# pixels are rendered, how far the world is drawn and how many frames are shown.
preset_next() {
  local choice=$1 scale fg=2 draw=0.70 traffic=0.50 crowd=0.50 rate=0 hd=1 water=0 name value
  case "$choice" in
    1|2) scale=50; fg=1; hd=0; draw=0.50 ;;
    3) scale=60; hd=0; draw=0.50 ;;
    4) scale=80; hd=0 ;;
    5) scale=100; hd=0 ;;
    6) scale=40; fg=1; draw=0.50; traffic=0.25; crowd=0.25 ;;
    7) scale=45; draw=0.50; traffic=0.35; crowd=0.35 ;;
    8) scale=60 ;;
    9) scale=66; draw=1.00 ;;
    10) scale=60; fg=1; hd=0; draw=0.40; traffic=0.20; crowd=0.20
        export SVX_STREAM_BUDGET="${SVX_STREAM_BUDGET:-2800}" ;;
    *) fail 'Choose a preset from 1 to 10.' ;;
  esac
  local output=1920x1080
  (( hd )) || output=1280x720
  case "${SILVEX_OUTPUT:-$output}" in
    1280x720|1664x936|1728x1080|1920x1080|2560x1080|2560x1440|3440x1440|3840x2160) output="${SILVEX_OUTPUT:-$output}" ;;
    *) fail 'Unsupported display size.' ;;
  esac
  local series_x=0
  [[ "$output" != 2560x1080 && "$output" != 2560x1440 && "$output" != 3440x1440 && "$output" != 3840x2160 ]] || series_x=1
  if [[ -n "${SILVEX_SCALE:-}" ]]; then
    [[ "$SILVEX_SCALE" == 3[3-9] || "$SILVEX_SCALE" == [4-9][0-9] || "$SILVEX_SCALE" == 100 ]] || fail 'Invalid render scale.'
    scale=$SILVEX_SCALE
  fi
  case "${SILVEX_FG:-}" in
    '') ;;
    0) fg=1 ;;
    1) if (( fg == 1 )); then fg=2; fi
       case "${SILVEX_FG_MULTIPLIER:-$fg}" in 2|3|4) fg=${SILVEX_FG_MULTIPLIER:-$fg} ;; *) fail 'Invalid frame generation multiple.' ;; esac ;;
    *) fail 'Invalid frame generation option.' ;;
  esac
  # 3x and 4x need a picture rendered at 43 % of the output or more.
  if (( fg > 2 && scale < 45 )); then scale=45; fi
  if [[ "${SILVEX_DETAIL:-0}" == 1 ]]; then draw=1.00; traffic=0.50; crowd=0.50; fi
  case "${SILVEX_LIGHT_WORLD:-0}" in
    0) ;;
    1) draw=0.40; traffic=0.20; crowd=0.20 ;;
    *) fail 'Invalid world detail setting.' ;;
  esac
  # The player's own numbers, in percent of what the game itself would do. They win over everything above.
  for name in DRAW TRAFFIC CROWD; do
    value=SILVEX_$name; value=${(P)value:-}
    [[ -n "$value" ]] || continue
    [[ "$value" == [0-9] || "$value" == [1-9][0-9] || "$value" == 1[0-4][0-9] || "$value" == 150 ]] || fail 'Invalid world detail setting.'
    [[ "$name" != DRAW ]] || (( value >= 20 )) || fail 'Invalid world detail setting.'
    printf -v value '%d.%02d' $(( value / 100 )) $(( value % 100 ))
    case "$name" in DRAW) draw=$value ;; TRAFFIC) traffic=$value ;; CROWD) crowd=$value ;; esac
  done
  # Water. 0 is the picture the game has by itself. 1 and 2 raise the game's own wave and surface levels.
  case "${SILVEX_WATER:-$water}" in
    0) unset SVX_WATER_WAVES SVX_WATER_TESSELLATION ;;
    1) export SVX_WATER_WAVES=2 SVX_WATER_TESSELLATION=1 ;;
    2) export SVX_WATER_WAVES=3 SVX_WATER_TESSELLATION=2 ;;
    *) fail 'Invalid water setting.' ;;
  esac
  water=${SILVEX_WATER:-$water}
  local most=$(most_scale "$output" $water); if (( scale > most )); then scale=$most; fi
  # The game reads the water the GPU made: heights, currents and calm areas. Without the last five kinds,
  # rivers and pools push swimmers, cars and boats to one side. The first 1.3 engine cannot copy them.
  [[ -f "$engine/.silvex-prebuilt" && "$(<"$engine/.silvex-prebuilt")" == 1.3-1 ]] ||
    export SVX_TEXTURE_BACK="${SVX_TEXTURE_BACK:-256x256f41,256x256f16,64x64f16,128x128f36,256x256f61,64x64f50,2048x128f62,4096x64f62,4096x64f57}"
  # How the frame between two rendered ones is made. 3x and 4x always follow the game's own motion.
  # flow checks every motion against both frames, fast does it on a smaller picture (0.3-0.36 ms less GPU/frame on M5),
  # motion moves the last frame along and leaves hard spots to MetalFX, metalfx is Apple's own. Before M5 all four are metalfx.
  local default_method=flow
  if [[ "$choice" == 7 || "$choice" == 10 ]] && (( $(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0) <= 17179869184 )); then
    default_method=fast
  fi
  local method=${SILVEX_FG_METHOD:-$default_method}
  case "$method" in
    flow) export SVX_METALFX_FG_SETTLE=1 SVX_METALFX_FG_PROJECT=1 SVX_METALFX_FG_FLOW_DIV=2 ;;
    fast) export SVX_METALFX_FG_SETTLE=1 SVX_METALFX_FG_PROJECT=1 SVX_METALFX_FG_FLOW_DIV=4 ;;
    motion) export SVX_METALFX_FG_SETTLE=0 SVX_METALFX_FG_PROJECT=1 ;;
    metalfx) export SVX_METALFX_FG_SETTLE=0 SVX_METALFX_FG_PROJECT=0 ;;
    *) fail 'Invalid frame generation method.' ;;
  esac
  # Fixes for the picture. Each works against something a small rendered picture shows, and each costs frames,
  # so they are off unless the player turns them on.
  for name in STEADY_EDGES SMOOTH_LIGHT SMOOTH_GLASS SCREEN_BLUR DARK_CORNERS HEAT_HAZE; do
    value=SILVEX_$name; [[ "${(P)value:-1}" == [01] ]] || fail 'Invalid picture setting.'
  done
  # Railings, wires and window bars that blink, and stepped outlines of what moves.
  if [[ "${SILVEX_STEADY_EDGES:-0}" == 1 ]]; then export SVX_METALFX_CALM=0.8 SVX_METALFX_CALM_EDGES=1 SVX_METALFX_RIM=1
  else unset SVX_METALFX_CALM SVX_METALFX_CALM_EDGES SVX_METALFX_RIM; fi
  # Dots on walls, grain in the shade of cars, frayed sun spots.
  if [[ "${SILVEX_SMOOTH_LIGHT:-0}" == 1 ]]; then export SVX_AMBIENT_NOISE_MOVES=1 SVX_METAL_AMBIENT_SMOOTH=1 SVX_METALFX_SOFT_LIGHT=1
  else unset SVX_AMBIENT_NOISE_MOVES SVX_METAL_AMBIENT_SMOOTH SVX_METALFX_SOFT_LIGHT; fi
  # Blocks in the reflections on car windows.
  if [[ "${SILVEX_SMOOTH_GLASS:-0}" == 1 ]]; then export SVX_GLASS_SMOOTH=5; else unset SVX_GLASS_SMOOTH; fi
  # The game's own screen effects, on as in the game.
  export SVX_DEPTH_OF_FIELD="${SILVEX_SCREEN_BLUR:-1}" SVX_HEAT_HAZE="${SILVEX_HEAT_HAZE:-1}"
  export SVX_VIGNETTE="${SILVEX_DARK_CORNERS:-1}" SVX_DARK_EDGES="${SILVEX_DARK_CORNERS:-1}"
  # Blur in motion, and the darker picture while aiming. Off here: at a low rendered rate they smear and hide more than they show.
  for name in MOTION_BLUR AIM_SHADE; do
    value=SILVEX_$name; [[ "${(P)value:-0}" == [01] ]] || fail 'Invalid picture setting.'
  done
  export SVX_MOTION_BLUR="${SILVEX_MOTION_BLUR:-0}" SVX_AIM_VIGNETTE="${SILVEX_AIM_SHADE:-0}"
  # The game's own quality levels above its standard ones.
  case "${SILVEX_PLANTS:-0}" in
    0) unset SVX_TREE_QUALITY SVX_SEE_THROUGH_SHADOWS SVX_GRASS_SHADOWS SVX_IMPOSTER_QUALITY ;;
    1) export SVX_TREE_QUALITY=1 SVX_SEE_THROUGH_SHADOWS=1 SVX_GRASS_SHADOWS=1 SVX_IMPOSTER_QUALITY=1 ;;
    *) fail 'Invalid detail setting.' ;;
  esac
  case "${SILVEX_LIGHTING:-0}" in
    0) unset SVX_LIGHTING_QUALITY SVX_TIMECYCLE_QUALITY SVX_POM_QUALITY SVX_LONG_SHADOWS ;;
    1) export SVX_LIGHTING_QUALITY=2 SVX_TIMECYCLE_QUALITY=1 SVX_POM_QUALITY=2 SVX_LONG_SHADOWS=1 ;;
    *) fail 'Invalid detail setting.' ;;
  esac
  # A frame goes to the screen once it is finished. Waiting for it on the GPU could stop the game for 4 seconds.
  export SVX_MTL4_PRESENT_WHEN_DONE=1 SVX_MTL4_RESET_AFTER_STALL=1 SVX_MTL4_QUEUE_RECOVERY="${SVX_MTL4_QUEUE_RECOVERY:-1}"
  # Guard frame generation against moderate/severe frame hitches and avoid torn geometry on shader bursts.
  export SVX_METALFX_FG_HITCH_SKIP="${SVX_METALFX_FG_HITCH_SKIP:-1}"
  export SVX_SDL_REPORT_MS="${SVX_SDL_REPORT_MS:-4}"
  # Community-reported compatibility fixes: distant scenery flicker (M3/M4 culling race) and overly dark shadows.
  if [[ "${SILVEX_FLICKER_FIX:-0}" == 1 ]]; then
    export SVX_WAIT_FOR_CULL=1
  fi
  if [[ "${SILVEX_BRIGHT_SHADOWS:-0}" == 1 ]]; then
    export SVX_AMBIENT_FLOOR="${SVX_AMBIENT_FLOOR:-0.34}"
    export SVX_AMBIENT_REFLECT_FLOOR="${SVX_AMBIENT_REFLECT_FLOOR:-0.22}"
  fi
  # Explicit M3/M4 (Apple GPU family 9) hang safeguard + universal <=16 GB worker/memory caps (M1/M2/M3/M4/M5).
  local _gpu_fam=0
  [[ -x "$engine/target/metal/gpu-family" ]] && _gpu_fam=$("$engine/target/metal/gpu-family" 2>/dev/null || print 0)
  if [[ "$_gpu_fam" == 1009 ]]; then
    export SVX_MTL4_ALIAS_VISIBILITY="${SVX_MTL4_ALIAS_VISIBILITY:-0}"
  fi
  if (( $(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0) <= 17179869184 )); then
    export SVX_METAL_BUF_HEAP_MB="${SVX_METAL_BUF_HEAP_MB:-64}"
    export SVX_GRAPHICS_BUDGET_MS="${SVX_GRAPHICS_BUDGET_MS:-250}"
    export SVX_COMPUTE_BUDGET_MS="${SVX_COMPUTE_BUDGET_MS:-250}"
    export SVX_METAL_RESET_ROOM_MB="${SVX_METAL_RESET_ROOM_MB:-1280}"
    export SVX_PREWARM_JOBS="${SVX_PREWARM_JOBS:-4}"
    export SVX_MSC_WORKERS="${SVX_MSC_WORKERS:-3}"
    export SVX_SUBRENDER_WORKERS="${SVX_SUBRENDER_WORKERS:-6}"
    export SVX_HEAP_SYNC_THREADS="${SVX_HEAP_SYNC_THREADS:-2}"
    export SVX_HEAP_FAST_SKIP="${SVX_HEAP_FAST_SKIP:-1}"
    export SVX_ELASTIC_STREAM_BUDGET="${SVX_ELASTIC_STREAM_BUDGET:-1}"
    export SVX_ELASTIC_CUT_MB="${SVX_ELASTIC_CUT_MB:-768}"
    export SVX_EARLY_CACHED="${SVX_EARLY_CACHED:-1}"
    export SVX_METAL_CUT_WAITS="${SVX_METAL_CUT_WAITS:-1}"
    export SVX_METAL_HITCH_MS="${SVX_METAL_HITCH_MS:-0}"
  fi
  rate=${SILVEX_PRESENT_HZ:-0}
  case "$rate" in
    0) # A MacBook Air has no fan. Rendering all it can heats it within minutes, and then it slows to
       # half. Half of the frames are generated, so a rate it can hold looks smoother than one it cannot.
       if (( fg > 1 )) && [[ "$(/usr/sbin/sysctl -n hw.model 2>/dev/null)" == *Air* ||
            "$(/usr/sbin/system_profiler SPHardwareDataType 2>/dev/null)" == *'Model Name: MacBook Air'* ]]; then
         # Four frames shown for each rendered one fill a 60 Hz screen at 15, with some rest for a warm Mac.
         if (( fg == 4 )); then rate=15; else rate=20; fi
       fi
       if [[ "$choice" == 10 ]]; then rate=30; fi ;;
    15|20|24|30|40|60) ;;
    *) fail 'Invalid frame rate.' ;;
  esac
  if [[ -n "${SILVEX_SHARP:-}" ]]; then
    [[ "$SILVEX_SHARP" == [0-9] || "$SILVEX_SHARP" == [1-9][0-9] || "$SILVEX_SHARP" == 100 ]] || fail 'Invalid sharpness.'
    printf -v SVX_METALFX_SHARPNESS '%d.%02d' $(( SILVEX_SHARP / 100 )) $(( SILVEX_SHARP % 100 ))
    export SVX_METALFX_SHARPNESS
  else
    export SVX_METALFX_SHARPNESS=0.35
  fi
  unset SVX_UPSCALER_MODE SVX_RENDER_SCALE SVX_RENDER_SIZE SVX_FRAME_RATE SVX_VIRTUAL_4K_UI SVX_DSTORAGE_MEMCACHE_MB
  if (( series_x )); then
    # 1440p and 4K: the engine's own large profile (tools/macos/sets/m4max-seriesx.txt). What is set here wins over it.
    export SVX_SET=m4max-seriesx SVX_CONSOLE=series-x SVX_VIRTUAL_4K_UI=0
    if [[ "$output" == 2560x1440 ]]; then SVX_VIRTUAL_4K_UI=1; fi
    # The way into MetalFX. FSR and the others take its place later, inside the engine: any other word here and
    # the game renders at full size, which does not fit, and stops while it starts.
    export SVX_UPSCALER=metalfx
    case "${SILVEX_UPSCALER_MODE:-balanced}" in
      balanced|quality|performance) export SVX_UPSCALER_MODE="${SILVEX_UPSCALER_MODE:-balanced}" ;;
      *) fail 'Invalid upscaler mode.' ;;
    esac
    if [[ -n "${SILVEX_SCALE:-}" ]]; then
      printf -v SVX_RENDER_SCALE '%d.%02d' $(( scale / 100 )) $(( scale % 100 ))
      export SVX_RENDER_SCALE
    fi
    # The profile keeps 1024 MB of game files in memory, which suits 36 GB or more.
    local cached=1024
    if (( $(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0) < 36507222016 )); then cached=256; fi
    export SVX_DSTORAGE_MEMCACHE_MB="${SILVEX_DSTORAGE_MEMCACHE_MB:-$cached}"
    [[ "$SVX_DSTORAGE_MEMCACHE_MB" == <1-8192> ]] || fail 'Invalid file cache size.'
  else
    if (( scale >= 44 && scale <= 66 )); then
      export SVX_UPSCALER_MODE="$scale%"
    else
      printf -v SVX_RENDER_SCALE '%d.%02d' $(( scale / 100 )) $(( scale % 100 ))
      export SVX_RENDER_SCALE
    fi
    local mem_bytes gpu_fam=0
    mem_bytes=$(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0)
    [[ -x "$engine/target/metal/gpu-family" ]] && gpu_fam=$("$engine/target/metal/gpu-family" 2>/dev/null || print 0)
    if (( mem_bytes > 0 && mem_bytes <= 17179869184 )) && [[ "$gpu_fam" == 1010 && -f "$engine/tools/macos/sets/m5-16gb-air.txt" ]]; then
      export SVX_SET=m5-16gb-air SVX_CONSOLE=series-s
    else
      export SVX_SET=16gb SVX_CONSOLE=series-s
    fi
    if [[ "$choice" == 10 ]]; then
      export SVX_DSTORAGE_MEMCACHE_MB="${SILVEX_DSTORAGE_MEMCACHE_MB:-256}"
    fi
  fi
  # Hardware ray tracing. Off unless the player turns it on: it takes more graphics time and memory, and shaders of its own.
  [[ "${SILVEX_RAYS:-0}" == [01] ]] || fail 'Invalid ray tracing option.'
  export SVX_GPU=metal RAYS="${SILVEX_RAYS:-0}" SVX_KEYMAP=pc SVX_KEYS="${SILVEX_TEST_KEYS:-}"
  export SVX_OUTPUT="$output" SVX_FIDELITYFX_METALFX=temporal
  export SVX_METALFX_FG=$(( fg > 1 )) SVX_FG_MULTIPLIER=$(( fg > 1 ? fg : 2 ))
  unset SVX_FRAME_RATE_START
  if (( rate )); then export SVX_FRAME_RATE="$rate"; fi
  # The intro and menus come before any generated frames, so a limit of 20 made them stutter. They cost
  # little: 30 there, and the limit above from the first drawn world on.
  if (( rate && rate < 30 )); then export SVX_FRAME_RATE_START=30; fi
  export SVX_DRAW_SCALE="$draw" SVX_TRAFFIC_DENSITY="$traffic" SVX_CROWD_DENSITY="$crowd"
  # Memory: a 16 GB Mac swaps, and the sound breaks, when old texture levels are kept as well.
  if (( $(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0) <= 17179869184 )); then export SVX_KEPT_MIPS_MB="${SVX_KEPT_MIPS_MB:-0}"; fi
  # The last step to the screen: MetalFX enlarges the finished picture to the screen's own pixels.
  # Without it macOS stretches 1080 lines over the whole panel, which looks soft.
  # Edge comes closer to a sharp picture than MetalFX's spatial scaler, for half of its graphics time.
  case "${SILVEX_SCALING:-edge}" in edge|metalfx|linear) ;; *) fail 'Invalid screen scaling option.' ;; esac
  case "${SILVEX_SCREEN_SCALE:-1}" in
    1) unset SVX_METAL_DRAWABLE; export SVX_METAL_RETINA=1 SVX_METAL_PRESENT_FILTER="${SVX_METAL_PRESENT_FILTER:-${SILVEX_SCALING:-edge}}" ;;
    0) export SVX_METAL_DRAWABLE=game ;;
    *) fail 'Invalid screen scaling option.' ;;
  esac
  export SVX_METAL_FPS_OVERLAY="${SVX_METAL_FPS_OVERLAY:-1}"
  # No coloured specks around lights in dark scenes and near water.
  export SVX_METALFX_TEMPORAL_CLAMP="${SVX_METALFX_TEMPORAL_CLAMP:-1}"
  # FSR 4 in place of MetalFX's temporal upscaler, only where the player built that part (docs/performance.md): it needs
  # AMD's model, which Silvex may not hand out.
  case "${SILVEX_FSR4:-0}" in
    0) unset SVX_FSR4 ;;
    1) if [[ -s "$engine/target/metal-fsr4/x86_64-unix/${file_name}_metal.so" && -s "$engine/target/metal-fsr4/fsr4-root" ]]; then
         export SVX_FSR4=1 SVX_FSR4_MODE="${SVX_FSR4_MODE:-lite}"
       else unset SVX_FSR4; print 'FSR 4 is not installed, so MetalFX upscales.'; fi ;;
    *) fail 'Invalid upscaler option.' ;;
  esac
  # What builds the full picture from the rendered one: a start value each, which SILVEX_LIVE can change during play.
  case "${SILVEX_UPSCALER:-metalfx}" in metalfx|fsr3|fsr1|bicubic|bilinear) export SILVEX_UPSCALER="${SILVEX_UPSCALER:-metalfx}" ;; *) fail 'Invalid upscaler option.' ;; esac
  case "${SILVEX_CAS:-0}" in 0|1) export SILVEX_CAS="${SILVEX_CAS:-0}" ;; *) fail 'Invalid sharpening option.' ;; esac
  # The fine detail MetalFX leaves soft, in place of plain sharpening. Another upscaler or CAS has its own.
  case "${SILVEX_FINE_DETAIL:-1}" in 0|1) export SILVEX_FINE_DETAIL="${SILVEX_FINE_DETAIL:-1}" ;; *) fail 'Invalid detail setting.' ;; esac
  # The game's own HDR picture, where the screen has room above white. Highlights are rolled off into what the screen can show
  # at that moment, and the map and text stay at the brightness of plain white. The made frames take the finished picture whole.
  case "${SILVEX_HDR:-0}" in
    0) export SVX_HDR=0 ;;
    1) export SVX_HDR=1 SVX_HDR_CAP="${SVX_HDR_CAP:-1}" SVX_HDR_TONE_MAP="${SVX_HDR_TONE_MAP:-1}" SVX_HDR_HUD="${SVX_HDR_HUD:-1}" SVX_METALFX_FG_SCENE=0 ;;
    *) fail 'Invalid HDR option.' ;;
  esac
  # Plugins the player added in Silvex, loaded from their own folder. Nothing goes into the game's folder.
  unset SVX_MODS SVX_MODS_DIR
  if [[ -n "${SILVEX_MODS:-}" ]]; then
    [[ "$SILVEX_MODS" == /* && -d "$SILVEX_MODS" ]] || fail 'The mods folder is missing. Open Mods in Silvex.'
    export SVX_MODS_DIR="Z:${SILVEX_MODS//\//\\}"
    print 'Mods on.'
  fi
  # Esc opens the game's menu and shows the mouse pointer. A click in the game hides it again.
  export SVX_ESC_MOUSE="${SVX_ESC_MOUSE:-1}"
  # Keyboard and controller are one player.
  export SVX_ONE_PAD=1
  # Which buttons the game draws: auto follows the device used last. Without this the engine always draws keys.
  case "${SVX_PROMPTS:=auto}" in auto|xbox|playstation|keyboard) export SVX_PROMPTS ;; *) fail 'Invalid button picture setting.' ;; esac
  local cushion=${SILVEX_AUDIO_CUSHION_MS:-60}
  [[ "$cushion" == 0 || "$cushion" == [1-9][0-9] || "$cushion" == 100 ]] || fail 'Invalid audio buffer.'
  export SVX_AUDIO_CUSHION_MS="$cushion" SILVEX_AUDIO_CUSHION_MS="$cushion" # Wine reads the second
  # The sound is mixed by its own real-time thread, not by whichever job thread is free: on a warm Mac those are slow.
  export SVX_MIXER_DIRECT="${SVX_MIXER_DIRECT:-1}"
  # Less work for the processor, which holds a warm MacBook Air back: the mixer's filters in the shape Rosetta runs best,
  # and path searches that empty only what they used. The engine compares the game's code first. 0 turns one off.
  export SVX_MIXER_FILTER="${SVX_MIXER_FILTER:-1}" SVX_PATH_TABLE="${SVX_PATH_TABLE:-1}"
  # Small graphics jobs whose size the game works out itself stay in one go: 1,000 take 2.3 ms in place of 17 on an M5.
  export SVX_MTL4_CLAMP_BARRIER="${SVX_MTL4_CLAMP_BARRIER:-1}"
  # Less work for each frame: the lamps that get a new shadow follow the graphics time (2 min on 16 GB Smooth/Low Memory,
  # 3 min elsewhere, 12 max, all while a frame takes under 28 ms), and two chores of the engine take less of the processor.
  local lamp_min=3
  if [[ "$choice" == 7 || "$choice" == 10 ]] && (( $(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0) <= 17179869184 )); then
    lamp_min=2
  fi
  export SVX_LAMP_SHADOWS="${SVX_LAMP_SHADOWS:-$lamp_min/33.3}" SVX_METAL_FAST_SLOTS="${SVX_METAL_FAST_SLOTS:-1}" SVX_METAL_SWEEP_SPREAD="${SVX_METAL_SWEEP_SPREAD:-1}"
  # 3x and 4x show their frames from a thread of their own. A window has three pictures to draw into, so the engine
  # stood still in every frame until the screen had shown an earlier one, and the graphics chip idled with it.
  export SVX_METALFX_FG_LINE="${SVX_METALFX_FG_LINE:-1}"
  # 4x makes as many frames as the screen still has room for, not always three. A warm Mac without a fan renders
  # 8 to 12 frames a second, and the screen now stays near 60 there.
  export SVX_METALFX_FG_FILL="${SVX_METALFX_FG_FILL:-1}"
  # A set number of frames on screen, whatever is rendered.
  case "${SVX_FG_TARGET:-}" in ''|40) ;; *) fail 'Invalid number of frames.' ;; esac
  # Steady 40 is for a warm MacBook Air, where the processor holds each frame back: 120 ms of work beside 50 ms of graphics.
  # Four of the game's busiest loops wait more politely (only where its code is the known one), and the threads a frame waits
  # for stay on the fast cores. The engine leaves both off by default. Not in the other sets, so that they can be compared.
  if [[ "${SVX_FG_TARGET:-}" == 40 ]]; then
    export SVX_HOT_CODE="${SVX_HOT_CODE:-1}" SVX_METAL_THREAD_PRIORITY="${SVX_METAL_THREAD_PRIORITY:-1}"
  fi
  # A MacBook Air, and every other Mac with a base chip, has four fast cores. The game's 13 job threads took all of them,
  # and the few threads that every frame passes through waited. They now go first. In the engine's own test on a MacBook
  # Air M5: 73 ms a frame, not 81. Also balance worker pools to 4P+6E cores on 16 GB fanless Macs to cut CPU contention,
  # heat, and memory pressure across every preset.
  if [[ -z "${SVX_THREAD_ORDER:-}" && "${SILVEX_FAST_CORES:-$(/usr/sbin/sysctl -n hw.perflevel0.physicalcpu 2>/dev/null)}" == 4 ]]; then
    export SVX_THREAD_ORDER=1
    export SVX_HOT_CODE="${SVX_HOT_CODE:-1}" SVX_METAL_THREAD_PRIORITY="${SVX_METAL_THREAD_PRIORITY:-1}"
    if (( $(/usr/sbin/sysctl -n hw.memsize 2>/dev/null || print 0) <= 17179869184 )); then
      export SVX_PREWARM_JOBS="${SVX_PREWARM_JOBS:-4}"
      export SVX_MSC_WORKERS="${SVX_MSC_WORKERS:-3}"
      export SVX_SUBRENDER_WORKERS="${SVX_SUBRENDER_WORKERS:-6}"
      export SVX_HEAP_SYNC_THREADS="${SVX_HEAP_SYNC_THREADS:-2}"
      export SVX_HEAP_FAST_SKIP="${SVX_HEAP_FAST_SKIP:-1}"
      export SVX_ELASTIC_STREAM_BUDGET="${SVX_ELASTIC_STREAM_BUDGET:-1}"
      export SVX_ELASTIC_CUT_MB="${SVX_ELASTIC_CUT_MB:-768}"
      export SVX_EARLY_CACHED="${SVX_EARLY_CACHED:-1}"
      export SVX_METAL_CUT_WAITS="${SVX_METAL_CUT_WAITS:-1}"
      export SVX_METAL_HITCH_MS="${SVX_METAL_HITCH_MS:-0}"
    fi
  fi
  # Made frames after the newest real one, which then waits for nothing, in place of between two.
  case "${SVX_FG_AHEAD:-0}" in 0|1) ;; *) fail 'Invalid response setting.' ;; esac
  # Text and the map stay whole in the frames 3x and 4x make.
  export SVX_FG_TEXT="${SVX_FG_TEXT:-1}"
  # The game is an app of its own, with Silvex's icon. macOS turns Game Mode on for it in full screen.
  export SILVEX_TITLE='Silvex Launcher' SVX_APP=1 SVX_APP_NAME='Silvex Launcher' SILVEX_GAME_MODE="${SILVEX_FULLSCREEN:-0}"
  if [[ -f "$here/Silvex.icns" ]]; then export SVX_APP_ICON="$here/Silvex.icns"; fi
  export SVX_SUPPORT_DIR="${SVX_SUPPORT_DIR:-$HOME/Library/Application Support/Silvex}"
  export SVX_SKIP_LAUNCHER_BUILD=1
  if (( series_x )); then
    print -r -- "$choice  console=series-x  set=$SVX_SET  output=$output  ui4k=$SVX_VIRTUAL_4K_UI  upscaler=$SILVEX_UPSCALER/$SVX_UPSCALER_MODE${SVX_RENDER_SCALE:+  scale=$scale%}  memcache=${SVX_DSTORAGE_MEMCACHE_MB}MB  FG=${fg}x $method  rate=${rate}  draw=$draw  traffic=$traffic  crowd=$crowd  water=$water  rays=$RAYS"
  else
    print -r -- "$choice  output=$output  scale=$scale%  FG=${fg}x $method  rate=${rate}  draw=$draw  traffic=$traffic  crowd=$crowd  water=$water  rays=$RAYS"
  fi
}

# Physical buttons of the pad to the game's, kept in one marked block of the engine's own controls file.
write_buttons() {
  local file=$1 map=${SILVEX_BUTTONS:-ABXYLR} names=(a b x y lb rb) base=ABXYLR text='' i j
  [[ ${#map} == 6 && "${(j::)${(@os::)map}}" == ABLRXY ]] || map=$base
  if [[ "$map" == "$base" && ! -f "$file" ]]; then return 0; fi
  mkdir -p "${file:h}"
  [[ ! -f "$file" ]] || text=$(/usr/bin/sed '/^; Silvex buttons$/,/^; Silvex buttons end$/d' "$file")
  if [[ "$map" != "$base" ]]; then
    text+=$'\n; Silvex buttons'
    # Position i is the game's button, the letter there is the physical one.
    for i in {1..6}; do
      j=${base[(i)$map[i]]}
      text+=$'\n'"pad_$names[j] = ${(U)names[i]}"
    done
    text+=$'\n; Silvex buttons end'
  fi
  if [[ ! -f "$file" || "$text" != "$(<"$file")" ]]; then
    print -r -- "$text" > "$file.new" && mv -f "$file.new" "$file"
  fi
}

# I J K L as the right stick, to look around without the mouse. The engine has had these keys from the start, but leaves them
# out, on foot too, while the mouse flies the plane (flight_mouse, 1 unless changed). So the block turns that off: planes
# then fly with I K and J L, as "Fly the plane with: keys" in the engine's settings (F10). Without the block the player's
# own line counts again. An engine that knows SILVEX_LOOK_BESIDE_MOUSE takes the keys beside the mouse on foot and in cars, and
# planes keep the mouse: nothing is written for it, and a block an earlier start wrote goes.
write_look_keys() {
  local file=$1 text='' block=0
  if [[ "${SILVEX_LOOK_KEYS:-}" == 1 ]] && ! has x86_64-pc-windows-gnullvm/release/$file_name.exe SILVEX_LOOK_BESIDE_MOUSE; then block=1; fi
  if (( ! block )) && [[ ! -f "$file" ]]; then return 0; fi
  mkdir -p "${file:h}"
  [[ ! -f "$file" ]] || text=$(/usr/bin/sed '/^; Silvex look keys$/,/^; Silvex look keys end$/d' "$file")
  if (( block )); then
    text+=$'\n; Silvex look keys\nflight_mouse = 0\n; Silvex look keys end'
  fi
  if [[ ! -f "$file" || "$text" != "$(<"$file")" ]]; then
    print -r -- "$text" > "$file.new" && mv -f "$file.new" "$file"
  fi
}

# The game's keys by their place on the keyboard: WASD is ZQSD on AZERTY. SILVEX_LAYOUT is the letter this keyboard has
# where a US one has A to Z. A key the player set in the game stays, also when the game wrote it into this part.
write_layout() {
  local file=$1 us=ABCDEFGHIJKLMNOPQRSTUVWXYZ letters=${SILVEX_LAYOUT:-} was='' line name keys text='' block='' part=0
  local -A usual own
  local -a defaults=(crates/*-hle/src/modules/controls-defaults.txt(N))
  (( $#defaults )) || return 0
  [[ ${#letters} == 26 && "${(j::)${(@os::)letters}}" == "$us" ]] || letters=$us
  if [[ "$letters" == "$us" && ! -f "$file" ]]; then return 0; fi
  placed() { # <keys> <letters>
    local key out=()
    for key in ${(s:, :)1}; do [[ "$key" == [A-Z] ]] && key=${2[${us[(i)$key]}]}; out+=("$key"); done
    print -r -- "${(j:, :)out}"
  }
  while IFS= read -r line; do
    [[ "$line" == [a-z]*' = '* && "$line" != pad_* ]] && usual[${line%% = *}]=${line#* = }
  done < "$defaults[-1]"
  if [[ -f "$file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line=${line%$'\r'}
      case "$line" in
        '; Silvex layout end') part=0; continue ;;
        '; Silvex layout '*) part=1; was=${line##* }; continue ;;
      esac
      name=''
      if [[ "$line" == [a-z]*=* ]]; then name=${${line%%=*}// /}; keys=${line#*=}; keys=${keys# }; keys=${keys% }; fi
      if (( part )); then
        # Silvex's own line, or one the game took out again.
        [[ -n "$name" && "$keys" != "$(placed "${usual[$name]:-}" "$was")" ]] || continue
      fi
      [[ -z "$name" ]] || own[$name]=1
      text+=$line$'\n'
    done < "$file"
  fi
  if [[ "$letters" != "$us" ]]; then
    for name in ${(ko)usual}; do
      keys=$(placed "$usual[$name]" "$letters")
      [[ -n "${own[$name]:-}" || "$keys" == "$usual[$name]" ]] || block+="$name = $keys"$'\n'
    done
    [[ -z "$block" ]] || text+="; Silvex layout $letters"$'\n'"$block; Silvex layout end"$'\n'
  fi
  if [[ ! -f "$file" || "${text%$'\n'}" != "$(<"$file")" ]]; then
    mkdir -p "${file:h}"
    print -rn -- "$text" > "$file.new" && mv -f "$file.new" "$file"
  fi
}

# Bring in the saves of the engine before this one, once. The originals stay where they are.
bring_saves() {
  local old="${engine:h}/$old_folder-1.2/target/wineprefix-play" saves
  export SVX_EARLIER_NAME=$old_name # where saves of an engine with that name are
  saves=$(if [[ -d "$old" && ! -L "$old" ]]; then export WINEPREFIX="$old"; fi; ./tools/macos/saves-folder.sh prepare) ||
    fail 'Could not prepare your saves. Nothing was changed. Free some disk space, then try again.'
  # An engine folder somebody chose in an earlier Silvex: its saves come in once too.
  old="${SILVEX_OLD_ENGINE:-}/target/wineprefix-play"
  if [[ "${SILVEX_OLD_ENGINE:-}" == /* && -d "$old" && ! -L "$old" ]]; then
    WINEPREFIX="$old" ./tools/macos/saves-folder.sh prepare >/dev/null ||
      fail 'Could not copy your earlier saves. Nothing was changed. Free some disk space, then try again.'
  fi
  write_buttons "$saves/controls.ini"
  write_layout "$saves/controls.ini"
  write_look_keys "$saves/controls.ini"
}

# Keep saved app IDs stable. Interactive numbers always match the current cards.
public_choice() {
  case "$choice" in
    1) if [[ -f "$engine/.silvex-timing" ]]; then export SILVEX_PRESENT_HZ="${SILVEX_PRESENT_HZ:-40}"; fi
       choice=6 ;;
    2) choice=7 ;;
    3) choice=8 ;;
    4) choice=10 ;;
    5) choice=9 ;;
    *) fail 'Choose a preset from 1 to 5.' ;;
  esac
}

# Every file the seven patches touch is compared with what they should make of it. Nothing is changed.
check_source() {
  [[ ( -f "$engine/.silvex-root" || -f "$engine/.$old_name-root" ) && -x "$engine/tools/macos/repro-native.sh" ]] ||
    fail 'The engine is missing. Open Setup in Silvex to install it.'
  # The ready-built engine is checked as one archive when it is installed, and needs no Git.
  [[ ! -f "$engine/.silvex-prebuilt" ]] && (( ! next )) || return 0
  git --version >/dev/null 2>&1 || fail "Git is missing. Run xcode-select --install, then try again."
  [[ $(git -C "$engine" rev-parse HEAD 2>/dev/null) == "$base" ]] ||
    fail 'This launcher needs the engine that comes with Silvex. Open Setup to install it.'
  local scratch
  scratch=$(mktemp -d "${TMPDIR:-/tmp}/silvex-check.XXXXXXXX") || fail 'Could not make a temporary folder. Free some disk space, then try again.'
  { stack_scan "$engine" "$scratch" || stack_state=error } always { /bin/rm -rf -- "$scratch" }
  case "$stack_state" in
    current) ;;
    earlier)
      # From the shader cache patch on, an earlier source still plays. Before it, some Macs stop at a black screen.
      (( stack_was >= 3 || stack_was == 1 )) || fail 'Update the engine in Setup before playing.'
      print 'This engine has the patches of an earlier Silvex. It still plays. Update it in Setup for steadier frames.' ;;
    legacy)
      [[ "${SILVEX_FULLSCREEN:-0}" != 1 ]] ||
        fail 'Use Setup to install the engine with fullscreen, or disable Fullscreen.'
      print 'Legacy patch detected. Use G to toggle DRIVE. H and F11 require setup 1.2.' ;;
    partial)
      # The keyboard patch alone was enough for the first release, and its builds still play.
      if (( $#stack_missing == 6 )); then
        print 'Only the keyboard patch is applied. It plays. For the rest, open Silvex and update the engine in Setup.'
        return 0
      fi
      fail "Not all patches are applied. Still missing, in this order: $stack_missing. Open Silvex and update the engine in Setup." ;;
    stock) fail 'The engine has no Silvex patches yet. Open Silvex and update the engine in Setup.' ;;
    error) fail 'Could not read the engine source. Check that its Git folder is complete.' ;;
    *) fail 'The engine source differs from the patches in this release. Undo your edits or use a separate checkout.' ;;
  esac
}

# has <file under target> <text>: the built file knows this setting.
has() { LC_ALL=C /usr/bin/grep -aqF -- "$2" "$engine/target/$1" 2>/dev/null }

check_runtime() {
  [[ -x "$engine/target/wine-cx/bin/wine" && -f "$engine/target/metal/x86_64-windows/${file_name}_metal.dll" &&
     -f "$engine/target/metal/x86_64-unix/${file_name}_metal.so" &&
     -f "$engine/target/x86_64-pc-windows-gnullvm/release/$file_name.exe" ]] ||
    fail 'Complete upstream setup.sh before launching.'
  if (( next )); then
    [[ -x "$engine/target/release/$file_name" && -f "$engine/target/metal/arm64-unix/${file_name}_metal.dylib" &&
       -d "$engine/target/wine-cx/lib/external/D3DMetal.framework" ]] ||
      fail 'The engine is incomplete. Choose Repair in Setup.'
    LC_ALL=C /usr/bin/grep -aqF 'SILVEX_SHADER_STATUS' "$engine/target/metal/x86_64-unix/${file_name}_metal.so" ||
      fail 'The engine is out of date. Choose Repair in Setup.'
    return 0
  fi
  /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null || fail 'Rosetta is missing. Run softwareupdate --install-rosetta, then try again.'
  if [[ "${SILVEX_PRESENT_HZ:-0}" != 0 || -e "$engine/.silvex-timing" ]]; then
    has metal/x86_64-unix/${file_name}_metal.so SILVEX_PRESENT_HZ || fail 'Update the engine in Setup or disable frame pacing.'
  fi
  # A patched source with an older build plays the older build. Say so before the game opens.
  if [[ "${stack_state:-}" == current ]]; then
    has metal/x86_64-unix/${file_name}_metal.so silvex.samples && has metal/x86_64-unix/${file_name}_metal.so SILVEX_BINARY_ARCHIVE ||
      fail 'Your Metal bridge is older than the patches. Rebuild the engine in Setup, or run setup.sh again.'
    has wine-cx/lib/wine/x86_64-unix/winecoreaudio.so SILVEX_AUDIO_CUSHION_MS && has wine-cx/lib/wine/x86_64-unix/ntdll.so SILVEX_WAIT_YIELD ||
      fail 'Wine was built before audio.patch, so the sound would break. Rebuild the engine in Setup, or run setup.sh again.'
  elif [[ -f "$engine/.silvex-prebuilt" || ( "${stack_state:-}" == earlier && ${stack_was:-0} -ge 3 ) ]]; then
    has metal/x86_64-unix/${file_name}_metal.so SILVEX_BINARY_ARCHIVE ||
      fail 'Your Metal bridge is out of date. Rebuild the engine in Setup or follow the manual upgrade guide.'
  fi
}

case "${1:-}" in
  --check-runtime)
    check_source
    check_runtime
    print 'Engine runtime and keyboard patch checked.'
    exit 0 ;;
  --controls) if (( next )); then controls_next; else controls; fi; exit 0 ;;
  --check)
    check_source
    for n in 1 2 3 4 5; do (choice=$n; public_choice; if (( next )); then preset_next "$choice"; else preset "$choice"; fi); done
    print 'Patch and profiles checked. No game opened.'
    exit 0 ;;
  --help|-h)
    print -r -- 'Usage: ./Play\ Silvex.command [--preview | --check | --check-runtime | --controls | 1..5 [local-game.exe]]'
    exit 0 ;;
esac

menu="$here/menu.py"
if [[ "${1:-}" == "--preview" ]]; then
  exec /usr/bin/python3 -I -B "$menu" --preview
fi
if [[ $# == 0 && -t 0 && -t 2 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb && -f "$menu" && -x /usr/bin/python3 ]]; then
  choice=$(/usr/bin/python3 -I -B "$menu") || exit 1
  [[ -n "$choice" ]] || exit 0
  printf '\033[1;38;5;86m  SILVEX   ·   PRESET %s\033[0m\n' "$choice"
  print 'Use only trusted files from a game you own. Wine can access your files.'
else
  print 'Silvex  /  Apple Silicon'
  print 'Purchase your own game. Only use local files you trust and have permission to use.'
  print 'This launcher uses upstream Wine. It does not isolate applications from your files.'
  if (( next )); then smooth='864 x 480 '; else smooth='960 x 544 '; fi
  print '1  Native 40     768 x 432   no generated frames, lowest input delay'
  print "2  Smooth 1080   $smooth  generated frames, for 16 GB Macs and MacBook Air"
  print '3  Quality 1080 1152 x 656   generated frames, longer view and full shadows'
  print '4  Low Memory    768 x 432   720p picture and fewer textures, for when a Mac swaps or a game quits'
  print '5  Detail 1080  1264 x 720   the most the game can render, for Max and Ultra chips with 32 GB'
  print '1, 2, 3 and 5 show 1920 x 1080. K shows controls.'
  choice=${1:-}
  if (( ! $# )); then
    while true; do
      read -r 'choice?Choose 1 to 5, K for controls, or Return to cancel. ' || exit 0
      case "$choice" in
        k|K) if (( next )); then controls_next; else controls; fi ;;
        '') exit 0 ;;
        *) break ;;
      esac
    done
  fi
fi
(( $# <= 2 )) || fail 'Too many arguments. Quote paths that contain spaces.'
if [[ "${SILVEX_SAVED_ID:-0}" != 1 ]]; then public_choice; fi
if (( next )); then preset_next "$choice"; else preset "$choice"; fi
check_source
check_runtime
exe=${2:-}
# Make shaders without starting the game.
prewarm() ( export SVX_PREWARM=$1 SVX_PREWARM_WINDOW=0; hand_over; exec ./tools/macos/repro-native.sh "$exe" )
# Lines for the app: SILVEX_PREPARING <made> <of>. A file named .skip-shaders in the cache folder ends it early.
every_shader() {
  local cache=${SVX_METAL_CACHE:-} mark line loader skip rc=0 now=0 far=0
  [[ "$cache" == /* ]] || return 0
  mark="$cache/.every-shader-$(<"$engine/.silvex-prebuilt")" 2>/dev/null || return 0
  # Ray tracing uses shaders of its own, so they are made once as well.
  if [[ "${RAYS:-0}" == 1 ]]; then mark+=-rays; fi
  # So does the large profile, which translates them another way.
  if [[ "${SVX_CONSOLE:-}" == series-x ]]; then mark+=-x; fi
  [[ ! -e "$mark" ]] || return 0
  # About 4 GB on a new installation, and the game needs room of its own.
  if (( ${SILVEX_FREE_KB:-$(/bin/df -k "$engine" | /usr/bin/awk 'END {print $4}')} < 8000000 )); then
    print 'Less than 8 GB is free, so shaders are made as the game needs them.'; return 0
  fi
  /bin/mkdir -p "$cache"; skip="$cache/.skip-shaders"; /bin/rm -f -- "$skip"
  loader=$( { print -r -- "$engine" | /usr/bin/sed 's/[][\.*^$+?(){}|]/\\&/g'; } )
  print 'SILVEX_PREPARING 0 1'
  ( while sleep 1 && kill -0 $$ 2>/dev/null; do
      [[ -e "$skip" ]] || continue
      /usr/bin/pkill -TERM -f "^$loader/.*translate --cache --pipelines" && /bin/rm -f -- "$skip"
    done ) &
  local watch=$!
  prewarm pipelines 2>&1 | while IFS= read -r line; do
    # First each shader is translated, then the Mac builds it. Both are one bar, in thousandths, that never moves back.
    if [[ "$line" =~ ': ([0-9]+) of ([0-9]+) containers' ]] && (( match[2] > 0 )); then now=$(( match[1] * 400 / match[2] ))
    elif [[ "$line" =~ ': ([0-9]+) of ([0-9]+) pipelines to make' ]] && (( match[2] > 0 )); then now=$(( 400 + match[1] * 599 / match[2] ))
    elif [[ "$line" == 'Metal pipelines: '* ]]; then print -r -- "$line"; continue
    else continue; fi
    if (( now > far && now < 1000 )); then far=$now; print "SILVEX_PREPARING $far 1000"; fi
  done || rc=$?
  kill $watch 2>/dev/null || true
  /bin/rm -f -- "$skip"
  if (( rc == 0 )); then : > "$mark"; else print 'The rest of the shaders are made as the game needs them.'; fi
  print 'SILVEX_PREPARING 1 1'
}
# Apple's Metal Performance HUD (man MetalPerformanceHUD), for the game only and not for the programs that make shaders first.
metal_hud() {
  case "${SILVEX_METAL_HUD:-0}" in
    0) ;;
    1) export MTL_HUD_ENABLED=1; print "Apple's Metal HUD on."
       if [[ "${SILVEX_HUD_OPACITY:-100}" == <1-99> ]]; then export MTL_HUD_OPACITY=$(printf '0.%02d' "$SILVEX_HUD_OPACITY"); fi ;;
    *) fail 'Invalid Metal HUD option.' ;;
  esac
}
if [[ -z "$exe" ]]; then
  exe=$(/usr/bin/osascript <<'PICK'
try
  set selectedFile to choose file with prompt "Choose the executable from your own compatible game folder"
  return POSIX path of selectedFile
on error number -128
  return ""
end try
PICK
  )
  [[ -n "$exe" ]] || exit 0
fi
exe=${exe:A}
[[ -f "$exe" && "${exe:e:l}" == exe ]] || fail 'Choose a local .exe file from your own game folder.'
[[ "$exe" != "$here/"* && "$exe" != "$engine/"* ]] ||
  fail 'Your game folder must be outside both repositories.'
export SVX_GAME_DIR="Z:$(printf '%s' "${exe:h}" | tr '/' '\\')"
cd "$engine"
hand_over
if (( next )); then
  /bin/rm -f -- target/pre(build|warm).????????(N.mh+24)
  bring_saves
  # Pipelines the last sessions needed are made before the game starts, not while it plays. On a first
  # start there are none yet.
  # "all" makes every pipeline the game lists, once for each engine. An interrupted one goes on where it stopped.
  if [[ "${SILVEX_PREPARE:-1}" == all ]]; then every_shader; fi
  if [[ "${SILVEX_PREPARE:-1}" != 0 ]]; then
    prewarm recent || print 'Shaders are prepared as the game starts.'
  fi
else
  print 'F switches vehicle mode. G corrects the mode. Keep this window open while playing.'
fi
metal_hud
# Apple's own switch for Game Mode, part of Xcode. It is put back to automatic when the game ends.
if [[ "${SILVEX_GAME_MODE:-0}" == 1 ]] && /usr/bin/xcode-select -p >/dev/null 2>&1 && policy=$(/usr/bin/xcrun -f gamepolicyctl 2>/dev/null) && [[ -x "$policy" ]] &&
   "$policy" game-mode set on >/dev/null 2>&1; then
  print 'Game Mode on.'
  trap '"$policy" game-mode set auto >/dev/null 2>&1' EXIT
  ./tools/macos/repro-native.sh "$exe" &
  game=$!
  trap 'kill -TERM $game 2>/dev/null' TERM INT HUP
  wait $game
  code=$?
  # A forwarded signal ends the first wait early. Stay until the game is gone.
  while kill -0 $game 2>/dev/null; do wait $game; code=$?; done
  exit $code
fi
exec ./tools/macos/repro-native.sh "$exe"
