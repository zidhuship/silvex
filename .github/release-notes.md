# Silvex 3.5.0

Silvex is a free, open-source macOS game launcher (`GPL-3.0-or-later`) for Apple Silicon. Version **3.5.0** brings **Console Game + Windows Game** selection, **Bottles** multi-engine management, **virtual storage allotment**, **ultrawide & display compatibility toggles**, **16 GB / M5 Air performance tuning**, **unified controller & WineBus configuration**, and **engine diagnostics**.

## New in 3.5.0

### Games & Navigation
- **Console Game & Windows Game options** on the Setup Wizard (`Add your game`), Setup page, Play page (**Change Game** switcher), and Sidebar.
- **Any 32-bit or 64-bit Windows `.exe` accepted** (`PE32` `0x014c` and `PE32+` `0x8664`) via `GameFile.inspectWindowsPE`, routing standard Windows executables cleanly into Bottles while keeping console-title validation intact.
- **Enhanced About section** on Setup with chip/RAM/macOS/runtime summary, `GPL-3.0-or-later` license info, and direct GitHub link (`⌘K` searchable).
- **External SSD readiness warning** using `volumeIsInternalKey` when a selected game lives on a non-internal drive.

### Bottles & Virtual Storage
- **Multi-engine Bottles** with checksum-verified `EngineManifest` v0 install (local JSON or URL), engine switching & one-click rollback, and renderer overlays (`D3DMetal`, `DXMT`, `DXVK`, `VKD3D`, `WineD3D`).
- **Allot Storage (`D:`–`Y:`):** instant **Folder Drives** and hard-capped **APFS Drives** (`.sparsebundle` via `hdiutil`) with a 2 GB host reserve, auto-mount on launch, and safe removal that never deletes custom external folders.
- **Full per-bottle controls:** Presets (`Default`, `Balanced`, `Max FPS`, `Legacy 32-bit`, `Debug HUD`), Windows version (`11`/`10`/`8.1`/`7`), macOS Game Mode `.app` wrapper, Large Address Aware (32-bit), Advertise AVX, MetalFX, DXR, Metal 4, Metal HUD, FPS limit, Retina DPI, Virtual desktop, DLL overrides, and optional compatibility shims (`int2e`, `nvapi`, `d3d12-stub`) with safe builtin-DLL detection and restore-on-disable.
- **Built-in tools & quality-of-life:** `winecfg`, `regedit`, `taskmgr`, `cmd`, `control`, `explorer`, one-off `Run .exe…`, `Stop Wine` (no false exit-code alert on user stop), per-program launch arguments, standalone `.app` shortcut export, streaming 250-line log viewer, and **Engine Diagnostics**.

### Performance, Graphics & Stability
- **16 GB Apple Silicon tuning (M1–M5):** lower-contention compiler/worker caps (`SVX_MSC_WORKERS=3`, `SVX_PREWARM_JOBS=4`, `SVX_SUBRENDER_WORKERS=6`, `SVX_HEAP_SYNC_THREADS=2`, `SVX_HEAP_FAST_SKIP=1`, `SVX_ELASTIC_STREAM_BUDGET=1`, `SVX_ELASTIC_CUT_MB=768`, `SVX_METAL_BUF_HEAP_MB=64`, `SVX_GRAPHICS_BUDGET_MS=250`, `SVX_COMPUTE_BUDGET_MS=250`, `SVX_EARLY_CACHED=1`, `SVX_METAL_CUT_WAITS=1`, `SVX_METAL_HITCH_MS=0`).
- **Apple M5 (`1010`) 16 GB Air profile** auto-selection (`SVX_SET=m5-16gb-air`), `SVX_MTL4_QUEUE_RECOVERY=1`, `SVX_METALFX_FG_HITCH_SKIP=1`, `SVX_METALFX_FG_FLOW_DIV=4` and `SVX_LAMP_SHADOWS=2/33.3` on Smooth 1080 / Low Memory, and `SVX_DSTORAGE_MEMCACHE_MB=256` on Low Memory.
- **Apple M3/M4 (`1009`) stability:** explicit `SVX_MTL4_ALIAS_VISIBILITY=0` safeguard.
- **Faster Steady Play memory response:** `35 s` normal low-memory step-down and `10 s` emergency step-down on severe pressure (`pressed && <5%` free).
- **Display aspect / ultrawide** (`1728x1080`, `2560x1080`, `3440x1440`), **Scenery flicker fix** (`SVX_WAIT_FOR_CULL=1`), and **Brighter shadows** (`SVX_AMBIENT_FLOOR=0.34`, `SVX_AMBIENT_REFLECT_FLOOR=0.22`) under **Graphics → More**.

### Controllers, Packaging & Localization
- **Unified WineBus & SDL2 sync:** native `__CX_UNIX_*` `user.reg` sync, batched UTF-16 `regedit /S` for 13 Sony/Nintendo `Hidraw=0` keys, background input, compatibility mode, Nintendo button labels, duplicate XInput suppression, and 4 ms analog coalescing.
- **Packaging & manifest tools:** `Silvex/Engine/manifest.py` (v0 generator/verifier), multi-threaded `xz` in `slim.py`, dual-arch stripping and optional helper/shim bundling in `pack.py`, and cache invalidation in `repack.py`.
- **9-language localization:** complete translations for every new string, verified by automated tests (**40/40** test groups passing).

Your existing games, saves (`~/Library/Application Support/Silvex`), settings, and built shaders are preserved.

## Install or update

1. Quit Silvex and any running game. Open **Silvex.dmg** and drag **Silvex** onto **Applications**.
2. `Silvex.app` is **ad-hoc signed** (`codesign --force --sign - --timestamp=none`, verified `--deep --strict` in GitHub Actions) without Apple notarization, so macOS blocks it on first launch. Open **System Settings → Privacy & Security** and choose **Open Anyway**.
3. Open **Setup** in Silvex to finish installing or updating the bundled engine (`engine-1.3-33`).

> **Note on bundled engine:** This GitHub release packages the published **`engine-1.3-33`** artifact verified by SHA-256. Local WoW64 Wine `26.3.0` + compiled C shim source changes are maintained separately in the engine worktree and are not bundled inside `engine-1.3-33`.

Silvex contains no game files and does not endorse pirated or leaked copies. Play only games you own.

## Source code

`engine-1.3-33-source.tar.gz` contains the complete source and Wine patches for the bundled `1.3-33` engine.
