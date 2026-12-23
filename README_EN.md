[🇰🇷 한국어](README.md) | **🇺🇸 English**

# DJMAX Mac Launcher

![DJMAX Mac Launcher Main Screen](docs/img/launcher-main.png)

A free, open-source dedicated launcher built to play [DJMAX RESPECT V](https://store.steampowered.com/app/960170/DJMAX_RESPECT_V/) smoothly on Apple Silicon Macs (M1 to M4) with low-latency audio, stable 240fps frame pacing, and consistent rhythm-game judgment.

> [!IMPORTANT]
> Launches strictly through the official Steam client. Game binaries and anti-cheat modules are never modified. Only macOS host settings and the open-source compatibility stack (`Wine`, `DXMT`, `MacCoreASIO`) are optimized.

---

## Why Use This Instead of CrossOver or Virtual Machines?

General tools like CrossOver, Sikarugir, or Parallels can boot DJMAX, but rhythm games demand **low key-sound latency, tear-free note scrolling, and consistent chord judgment**. This launcher focuses exclusively on DJMAX RESPECT V and optimizes three core areas:

| Core Area | General Tools (CrossOver, Parallels, etc.) | DJMAX Mac Launcher |
|---|---|---|
| **Audio Latency (ASIO)** | Default audio layers add delay and drift out of sync over longer tracks | Built-in **MacCoreASIO** native CoreAudio ASIO driver selectable directly in `F10 > SOUND`. Lowers key-sound delay (64 samples) and locks audio clock sync until the end of the song without muting Discord or YouTube |
| **Refresh Rate & Note Scroll** | Notifications, HDR switching, window compositing, and BGA load cause subtle micro-stutters | Disables frame-cap back-pressure and HDR compositing, auto-hides background apps, and toggles Do Not Disturb. Runs steadily at **120fps / 240fps** in Windowed mode with Apple hardware-accelerated BGA playback |
| **Key Input & Judgment** | IME switching, key-hold popups, macOS App Nap, and Steam background load cause inconsistent judgment | Direct fastpath for normal keys and independent Left/Right Shift (side tracks), auto-locked English (`ABC`) input on focus, App Nap disabled, and Steam web helpers isolated to E-cores |
| **Cost & Setup** | Paid subscription or complex manual bottle tuning | **100% free open-source**, automatic Apple Silicon hardware detection, 1-click engine download, external SSD support, and automatic macOS settings restore on exit |

---

## Real Gameplay Verification

Tested during continuous real-world play on Apple Silicon:

![Real macOS In-Game Gameplay Demo](docs/img/gameplay-demo.gif)

| Cross Destiny (feat. Moreen) (4B SC 5) | Tok! Tok! Tok! (Lena) (4B SC 4) |
|---|---|
| ![Cross Destiny 4B SC 100.00% PERFECT PLAY](docs/img/result-cross-destiny-pp.jpg) | ![Tok! Tok! Tok! 4B SC 99.98% MAX COMBO](docs/img/ingame-result-9998.jpg) |

| Cattleya (4B SC 13) | Eternal Devotion (4B SC 12) |
|---|---|
| ![Cattleya 4B SC 13 99.29% MAX COMBO](docs/img/result-cattleya.jpg) | ![Eternal Devotion 4B SC 12 99.57% MAX COMBO](docs/img/result-eternal-devotion.jpg) |

| Eternalize (4B SC 10) | Sync-Holic (feat. VOYOON) (4B SC 8) |
|---|---|
| ![Eternalize 4B SC 10 99.90% MAX COMBO](docs/img/result-eternalize.jpg) | ![Sync-Holic 4B SC 8 99.90% MAX COMBO](docs/img/result-sync-holic.jpg) |

- **Test Machine**: MacBook Pro (Apple M4 Pro, 48GB)
- **Launcher Settings**: Auto Optimal Mode (64 Samples audio, Unlimited refresh rate, Hide background apps, Do Not Disturb automation)
- **In-Game Settings**: Windowed `1800 × 1013`, `240 fps`, Anti-Aliasing `Off`, `MacCoreASIO 64`, Input Polling `1000`, `BGA OFF`, Judgment Timing `2`
- **42-Minute Continuous Session**: Held **239.8 to 240.0 FPS** throughout active play with zero thermal throttling or perceptible frame drops. Verified from 4B SC `100.00% PERFECT PLAY` up to high-density SC 12 to 13 `MAX COMBO`.

---

## Quick Start (One-Click Install)

**Requirements**: Apple Silicon Mac (`M1` to `M4`), `macOS 14.0+`, official Steam copy of `DJMAX RESPECT V`

### Option 1. Download Ready-to-Run App (Recommended, No Terminal Build)

1. Download **`DJMAX-Launcher-v0.1.0.dmg`** from [GitHub Releases](https://github.com/hangyodong123/djmax-respect-v-for-mac/releases/latest).
2. Open the DMG and drag **`DJMAX Launcher.app`** into your **`Applications`** folder.
3. Open **`DJMAX Launcher.app`** and click:
   - **Step 1: One-Click Engine Install** (automatically downloads and verifies the custom Wine + DXMT + MacCoreASIO engine)
   - **Step 2: One-Click Steam Install** → log in via **Open Steam** and install DJMAX RESPECT V
   - **Launch DJMAX RESPECT V**

> [!NOTE]
> Because this is a free, unsigned open-source app, macOS Gatekeeper may show a warning on first launch. Open **System Settings > Privacy & Security > Open Anyway**, or run once in Terminal:
> ```bash
> xattr -cr "/Applications/DJMAX Launcher.app"
> ```

> [!TIP]
> Running low on internal SSD space? Click **Change Storage Folder (External SSD)...** inside the launcher to keep the Steam game library on an external SSD.

<details>
<summary><b>🛠 Option 2. Build From Source (For Developers, Requires Homebrew)</b></summary>

<br>

```bash
# 1. Clone and package the macOS launcher app
git clone https://github.com/hangyodong123/djmax-respect-v-for-mac.git
cd djmax-respect-v-for-mac
chmod +x scripts/package-app.sh scripts/install-engine.sh scripts/build-custom-engine.sh
./scripts/package-app.sh
cp -R "dist/DJMAX Launcher.app" "/Applications/DJMAX Launcher.app"

# 2. Install pinned baseline Wine Staging (11.23) + DXMT (v0.81)
./scripts/install-engine.sh

# 3. Compile custom low-latency engine + MacCoreASIO (~5 min)
./scripts/build-custom-engine.sh
```

</details>

---

## Recommended Settings

These settings delivered the cleanest timing and scrolling across 42 minutes of continuous play:

| Category | Recommended Setting | Notes |
|---|---|---|
| **Launcher Mode** | `Auto Optimal (Recommended)` | Auto-configures 64 Samples (128 on fanless Air), Unlimited refresh cap, Hide background apps |
| **DISPLAY (`F10`)** | `Windowed`, `1800 × 1013`, Anti-Aliasing `Off`, `240 fps` | Windowed is recommended (`240 fps` for lowest latency / `120 fps` for cooler temps or 60Hz Macs) |
| **SOUND (`F10`)** | `[ASIO] DJMAX Mac CoreASIO`, Buffer `Min (64)` | Background sound `OFF`. Wired headphones or USB DAC recommended (built-in speakers also work) |
| **CONTROL (`F10`)** | `Input Rate 1000 (1ms)`, Vibration `OFF` | Best balance for built-in and wired keyboards (`4000` adds heat without noticeable gain) |
| **GAME (`F10`)** | `BGA OFF` (or `ON`), Opening Movie `OFF`, **Judgment Timing `2`**, Note Output `0ms` | Auto Pause on Focus Out `ON`. Fine-tune Judgment Timing (`2`) to match your speakers or DAC |

<details>
<summary><b>📸 View Verified In-Game Settings Screenshots (DISPLAY / GAME / SOUND / CONTROL)</b></summary>

<br>

| DISPLAY SETTING | GAME SETTING |
|---|---|
| ![DISPLAY SETTING](docs/img/setting-display.jpg) | ![GAME SETTING](docs/img/setting-game.jpg) |

| SOUND SETTING | CONTROL SETTING |
|---|---|
| ![SOUND SETTING](docs/img/setting-sound.jpg) | ![CONTROL SETTING](docs/img/setting-control.jpg) |

</details>

---

## Detailed Guides (Click to Expand)

<details>
<summary><b>🍎 macOS Checklist & Focus Mode (Do Not Disturb) Automation</b></summary>

<br>

- **Low Power Mode OFF**: Turn off in `System Settings > Battery`, otherwise ProMotion drops from 120Hz to 60Hz.
- **Sticky Keys & Slow Keys OFF**: Turn off in `System Settings > Accessibility > Keyboard` so rapid Shift side-track presses never trigger system dialogs.
- **Automatic Do Not Disturb (Apple Shortcuts)**: Even a single notification banner can break direct display presentation and cause a brief frame hitch. Create two 1-action shortcuts in the macOS **Shortcuts** app so Focus Mode toggles automatically when the game starts and exits:
  1. Shortcut name `DJMAX 방해금지 켜기` → Action: **Set Focus** → Turn **Do Not Disturb On** until **Turned Off**
  2. Shortcut name `DJMAX 방해금지 끄기` → Action: **Set Focus** → Turn **Do Not Disturb Off**
  3. Enable the **Focus Mode Automation** toggle inside the launcher's Advanced Settings.

</details>

<details>
<summary><b>⚙️ Technical Architecture (4 Custom Wine Patches, MacCoreASIO, CLI Diagnostics)</b></summary>

<br>

#### Custom CrossOver 26.3.0 Open-Source Wine Patches (`scripts/patches/`)
- `01-winecoreaudio-lowlatency-period.patch`: Lowers stock Wine's fixed `5~10ms` audio period floor down to `DJMAX_AUDIO_PERIOD_FRAMES` (`0.67~2.67ms`).
- `02-kernelbase-steam-inproc-gpu.patch`: Appends `--in-process-gpu` to `steamwebhelper.exe` at spawn time to fix black Steam UI windows under DXMT without touching Steam binaries.
- `03-mfplat-dxmt-bga-video.patch`: Routes Unity 6 `VideoPlayer` away from unimplemented DXGI shared handles so Apple VideoToolbox decodes full-color BGA video in hardware (`GPU < 1ms`).
- `04-winemac-raw-key-fastpath.patch`: Dispatches key and Left/Right Shift events directly to `WineWindow`, caches macOS IME state atomically, and activates `NSActivityLatencyCritical` inside the game process to disable App Nap and timer coalescing.

#### Audio, Display & Process Isolation
- **DXMT Direct Presentation**: Explicitly passes `d3d11.preferredMaxFrameRate=0` and `dxgi.forceSDR=True` to avoid Metal presentation back-pressure and HDR compositing.
- **MacCoreASIO (`driver/maccoreasio/`)**: Clean-room Win64 ASIO 2.3 COM driver bridged to CoreAudio real-time threads via lock-free SPSC ring buffers, unified `mach_continuous_time` clock alignment, pre-start buffer priming, and underrun resynchronization.
- **WatchdogGuard**: Prioritizes `DJMAX RESPECT V.exe` and `wineserver` on Apple Silicon P-cores, isolates `steamwebhelper.exe` to E-cores, and automatically restores macOS audio/IME settings even after unexpected crashes.

#### CLI Diagnostics (`djmax-cli`)
```bash
CLI="/Applications/DJMAX Launcher.app/Contents/Resources/djmax-cli"

"$CLI" doctor        # Inspect engine, CoreAudio latency, disk space, accessibility keys
"$CLI" audio-probe   # Measure active output device buffer & hardware/stream latency (ms)
"$CLI" hud-report    # Analyze Metal HUD frame intervals (p50/p95/p99/p99.9/max) after play
"$CLI" recover       # Manually restore macOS audio & input settings after an abnormal exit
```

</details>

<details>
<summary><b>❓ FAQ & Complete Uninstall</b></summary>

<br>

#### Frequently Asked Questions
- **Q. Does this work on M1, M2, and M3 Macs as well?**
  Yes. Any Apple Silicon Mac (`M1` to `M4`) running `macOS 14.0+` is supported. Fanless Air models automatically default to a safe `128 Samples` buffer, and `120 fps` + `BGA OFF` is recommended on 8GB RAM or 60Hz models.
- **Q. Why Windowed mode with Unlimited refresh rate instead of Fullscreen?**
  On macOS, external DXMT frame caps or overlapping windows force WindowServer compositing, adding display latency. Windowed mode with hidden background apps and no external cap produced the lowest latency and cleanest pacing.
- **Q. Is 32 Samples always better than 64 Samples?**
  The difference between 64 and 32 samples is under `0.7ms`, while built-in MacBook speakers alone add ~`14ms` of DSP latency. Keep `64 Samples` for stability, and connect wired headphones or a USB DAC first if you want a major latency drop.

#### Complete Uninstall
Remove these two paths to completely uninstall the launcher, engine, bottle, and settings:
1. Launcher app: `/Applications/DJMAX Launcher.app`
2. Engine, bottle, and config data: `~/Library/Application Support/DJMAXMac` (plus your external SSD folder if configured)

</details>

---

## Bug Reports & Contributions

If you run into issues (especially on M1/M2/M3 Macs or specific audio interfaces) or have improvement ideas, feel free to open an [Issue](https://github.com/hangyodong123/djmax-respect-v-for-mac/issues) or [Pull Request](https://github.com/hangyodong123/djmax-respect-v-for-mac/pulls).

---

## License & Disclaimer

- Launcher UI, host optimizer, CLI (`Sources/`, `Tests/`): **MIT License** ([LICENSE](LICENSE))
- Wine patches and `MacCoreASIO` driver (`scripts/patches/`, `driver/maccoreasio/`): **LGPL-2.1-or-later** ([LICENSE-LGPL-2.1](LICENSE-LGPL-2.1))
- All rights to *DJMAX RESPECT V* game content and assets belong to NEOWIZ and Rocky Studio.
- This is an unofficial open-source project with no affiliation or endorsement from NEOWIZ, Rocky Studio, CodeWeavers, Valve, or Steinberg. All product names and trademarks belong to their respective owners.
