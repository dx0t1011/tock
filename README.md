# Tock

Mechanical keyboard sounds for macOS and Windows. Tock sits in the menu bar or the notification area, plays a recorded key hit while you type and stays silent during password fields, calls and screen sharing.

![Tock Sounds panel](docs/sounds.png)

## Two apps, one sound library

| Platform | What runs |
|---|---|
| macOS 14.2+ | Native AppKit app in `macos/` — dark matte-glass interface, burgundy accent, mascot, statistics |
| Windows 10/11 x64 | Tauri app in `src-tauri/` — the same dark glass interface, tray menu and silence rules |

Both read the same recordings from [`packs/`](packs): fifteen takes of ten keyboards, no synthesis. One catalog means one audio set to maintain, and the same sounds on both systems. The public macOS app ships without the mascot art and without personal-use recordings — those live only in a local build.

## Install

Download the build for your system from [GitHub Releases](https://github.com/dx0t1011/tock/releases). Development builds are available as workflow artifacts under [Actions](https://github.com/dx0t1011/tock/actions).

**Choose the right macOS build first.** Run `uname -m` in Terminal: `arm64` means Apple Silicon, `x86_64` means Intel.

| Your machine | Download |
|---|---|
| Apple Silicon, native app | `Tock-arm64.zip` |
| Intel, native app | `Tock-x64.zip` |
| Windows 10/11 | `Tock-1.1.0-windows-x64.msi` or `...-portable.zip` |

- **macOS** — Unzip and move Tock.app to Applications. Builds use an ad-hoc signature. On first launch, Control-click the app and choose **Open**; if macOS asks, allow it in **System Settings → Privacy & Security**. To clear the quarantine flag yourself: `xattr -d com.apple.quarantine /Applications/Tock.app`. Then enable **Privacy & Security → Input Monitoring** for Tock. Preview in the settings window plays without that permission.
- **Windows** — Run the x64 MSI, or extract the portable ZIP and open Tock.exe. An unsigned build may show SmartScreen: **More info → Run anyway**. The app uses the system WebView2 runtime; if it is missing, install Microsoft's [Evergreen runtime](https://developer.microsoft.com/microsoft-edge/webview2/).

## Sounds

Ten keyboards, fifteen variants, all real recordings: Rainy 75 (four takes), Cherry MX Blue, Black, Brown and Red (ABS and PBT keycaps each), Topre Purple Hybrid, Everglide Oreo (two takes), NovelKeys Cream, Aula F75 and MAD60 HE.

Variants of one keyboard sit inside its row as chips, so the list stays short. On macOS the recordings are cut per key, which keeps each pack small. Authors, licenses and sources are in [CREDITS.md](CREDITS.md); every pack folder keeps its own license file. Packs marked “personal use” upstream are not redistributed, and nothing is synthesized.

**Keys** controls how hits sound: stereo position, release sounds, modifier volume. **Silence** mutes protected input and listed foreground apps; macOS also checks mirrored displays and, on 14.2+, an active microphone, Windows checks password controls exposed by UI Automation, remote sessions and presentation mode. Typed text is never requested or stored.

Both apps share one interface language: a dark matte-glass surface with a single burgundy accent (#6D001A), keyboards as rows with variant chips, and Russian copy. The mascot belongs to the local build only: its art is not in this repository, so a public build simply has no mascot.

## Uninstall

Quit Tock from its tray menu. On macOS, move Tock.app to Trash. On Windows, uninstall the MSI in Settings → Apps or delete the portable folder. To also remove preferences and imported packs, delete `~/Library/Application Support/Tock/` or `%APPDATA%\Tock\` respectively.

## Development

**Native macOS app.** Needs the Xcode command line tools; no other dependencies.

```sh
cd macos
./build.sh            # сборка в macos/build/Tock.app
./build.sh --install  # и установка в /Applications
TOCK_ARCH=arm64 ./build.sh   # под конкретную архитектуру, как в CI
```

The app also carries self-checks: `Tock --selftest` verifies every bundled pack, `Tock --snapshot <folder>` renders each settings page to PNG, `Tock --demo <pack> <file.wav>` renders a listenable preview.

**Windows and the shared Tauri app.** Needs stable Rust, Node 22 and the native Tauri prerequisites; on Windows the MSVC C++ build tools and the Windows SDK.

```sh
npm ci
npm run tauri dev
npm run check
npm run build
cargo check --locked
cargo test --locked
```

[`scripts/sync-packs.py`](scripts/sync-packs.py) rebuilds `packs/` from the working recordings and regenerates `packs/checksums.json`; the Rust build script rejects a pack whose checksum does not match.

## Performance

Measured on a macOS arm64 release build of the native app: 16 MB app bundle including all recordings, about 100 MB RSS once launched, and 0–0.3% CPU at idle — the key tap and the panel are the only things that wake it. The earlier Tauri build measured 10.66 MiB, ~75 MB RSS at idle and 2.66 ms p95 queue-to-PCM latency; details are in [docs/perf.md](docs/perf.md).

[Specification](SPEC.md) · [Task reports](docs/progress.md) · [Manual QA](docs/manual-qa.md) · [License](LICENSE)
