<p align="center"><img src="docs/icon.png" width="112" alt="Silvex icon"></p>

<h1 align="center">Silvex Launcher</h1>

<p align="center"><b>Play any game on your Mac.</b><br>Silvex is a macOS game launcher. It installs its own engine, sets the picture for your Mac and starts the compatible game you already own.</p>

<p align="center"><a href="https://silvexlauncher.com/"><b>silvexlauncher.com</b></a></p>

<p align="center">
<a href="https://github.com/zidhuship/silvex/releases/latest/download/Silvex.dmg"><img src="docs/download-silvex.svg" width="306" alt="Download Silvex 3.5.0"></a>
</p>

<p align="center">
<a href="https://buymeacoffee.com/zidhuxd"><img src="docs/buy-me-a-coffee.svg" width="143" alt="Buy me a coffee"></a>
<a href="https://t.me/+HoHORj9xV2QzY2E9"><img src="docs/get-help.svg" width="150" alt="Join the support group on Telegram"></a>
</p>

<p align="center">Free and open source. Apple Silicon, 16 GB, macOS 26.4 or newer.</p>

<p align="center"><img src="docs/play-page.png" width="800" alt="The Play page of Silvex on a Mac"></p>

## What it does

- **Console Game & Windows Game support.** Choose either a **Console Game** folder/`.exe` or any 32-bit (`i386`) / 64-bit (`x86_64`) **Windows Game** `.exe` from the Setup Wizard, Setup page, Play switcher (**Change Game**), or Sidebar.
- **Bottles & multi-engine manager.** Isolated Windows prefixes with checksum-verified `EngineManifest` v0 installs, engine switching and rollback, D3DMetal / DXMT / DXVK / VKD3D / WineD3D selection, built-in Windows tools (`winecfg`, `regedit`, `taskmgr`, `cmd`, `control`, `explorer`), per-program launch arguments, standalone `.app` shortcut export, streaming log viewer, presets, and **Engine Diagnostics**.
- **Allot Storage for Bottles.** Create instant **Folder Drives** or hard-capped **APFS Drives** (`.sparsebundle`, `D:`–`Y:`) with a 2 GB host safety reserve, auto-mount on launch, and safe removal.
- **Smoother to look at.** Up to three made frames for each real one, with 2x, 3x and 4x frame generation, MetalFX/FSR upscaling, **Display aspect / ultrawide** (`16:10` `1728x1080`, `21:9` `2560x1080` and `3440x1440`), **Scenery flicker fix**, and **Brighter shadows**.
- **Tuned for 16 GB Apple Silicon.** Lower-contention compiler/worker caps across all `<=16 GB` Macs, Apple M5 `1010` profile (`m5-16gb-air`), M3/M4 (`1009`) alias-visibility safeguard, faster **Steady play** memory-pressure response, and an external SSD readiness warning.
- **Controller, keyboard and mouse.** Unified SDL2 HIDAPI settings, WineBus `__CX_UNIX_*` sync, batched Sony/Nintendo `Hidraw=0` overrides, background input, Nintendo button labels, duplicate XInput suppression, AZERTY/QWERTZ/Colemak layouts, and custom key binding.
- **Runtime compatibility controls.** Per-bottle toggles for MetalFX, DXR, Metal 4, Metal HUD, FPS limit, D3D12 fallback stub, Direct syscall (`int 0x2e`) shim, Modern GPU driver version shim, Hide Wine exports, DLSS signature redirect, Large Address Aware (32-bit), Advertise AVX, macOS Game Mode wrapper, Windows version, Retina DPI, Virtual desktop, and DLL overrides.
- **Settings in a code, saves, mods, nine languages.** Shareable setup codes (**Graphics → Overview → Enter Code…** or `⌘K`), `.svx` save files (`~/Library/Application Support/Silvex`), non-destructive mods, no account, no ads, and no analytics.

<a id="set-up"></a>

## Set up in four steps

1. **Install the app.** [Download Silvex.dmg](https://github.com/zidhuship/silvex/releases/latest/download/Silvex.dmg) and drag **Silvex** onto **Applications**.
2. **Allow it.** Releases are ad-hoc signed without Apple notarization, so macOS blocks Silvex the first time. Choose **System Settings → Privacy & Security → Open Anyway**. [Why?](VISION.md#why-is-the-dmg-not-signed)
3. **Install the engine.** Open **Setup** and follow the steps. You also need Rosetta and Apple's free [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/).
4. **Add your game.** Choose **Console Game** or **Windows Game** and click **Play** (or **Run** in Bottles). The first start of a console title takes about 20 minutes while shaders are built.

## Check your Mac

| | |
| --- | --- |
| **Chip** | Apple Silicon. M3 or newer is better |
| **Memory** | 16 GB |
| **macOS** | 26.4 or newer. On macOS 15 to 26.3, Silvex builds an older engine on your Mac, which takes about an hour |
| **Space** | 2 GB for the engine and 4 GB for shaders, plus your game |
| **Game** | A compatible console build that you are entitled to use. Silvex has no game files and no links to them. We do not support leaked or pirated copies |
| **Tested on** | One Mac, a MacBook Air M5 with 16 GB. The game itself draws far fewer than 60 frames a second there. [See the measurements](docs/performance.md) |

## Help

Ask in the [support group on Telegram](https://t.me/+HoHORj9xV2QzY2E9), or read the [guide](docs/guide.md). New to this? Read [how to play games on a Mac](https://silvexlauncher.com/play-games-on-mac). See also [is it safe?](SECURITY.md), [what is inside](docs/breakdown.md) and our [vision](VISION.md).

<a id="build-silvex"></a>

## Open source

The launcher and the **Silvex Engine** are both public. We develop and build the engine ourselves, and its source is in the [engine branch](https://github.com/zidhuship/silvex/tree/engine).

To build the app, you need Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/zidhuship/silvex.git
```

```bash
./silvex/Silvex/build.sh --dmg
```

This builds the app without the ready-made engine. [GitHub Actions](.github/workflows/release.yml) builds the DMG on the release page, with an engine that was built beforehand.

## License

Made by [@zidhuxdev](https://github.com/zidhuxdev). [GPL-3.0-or-later](LICENSE), without warranty. [NOTICE](NOTICE) has the history and credits. Not affiliated with any game developer, publisher or platform holder.
