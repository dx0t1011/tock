# Tock

Mechanical keyboard sounds for macOS 13+ and Windows 10/11 x64. Tock lives in the menu bar or notification area. A left click opens the panel. A right click opens the quit menu.

![Tock Sounds panel](docs/sounds.png)

## Install

Download the archive for your architecture or the Windows installer from [GitHub Releases](https://github.com/dx0t1011/tock/releases). Development builds are available as workflow artifacts under [Actions](https://github.com/dx0t1011/tock/actions).

**Choose the right macOS build first.** Run `uname -m` in Terminal: `arm64` means Apple Silicon, `x86_64` means Intel. An x86_64 build will not start on Apple Silicon unless Rosetta 2 is installed; macOS reports `Bad CPU type in executable` or error `-10669`.

| Your Mac | Download |
|---|---|
| Apple Silicon (`arm64`) | `Tock-0.1.0-macos-arm64.zip` |
| Intel (`x86_64`) | `Tock-0.1.0-macos-x64.zip` |
| Windows 10/11 | `Tock-0.1.0-windows-x64.msi` or `...-portable.zip` |

- **macOS** — Unzip and move Tock.app to Applications. Builds use an ad-hoc signature. On first launch, Control-click the app and choose **Open**. On macOS versions that require it, use **System Settings → Privacy & Security → Open Anyway** after attempting to open it. For a verified download, the command `xattr -d com.apple.quarantine /Applications/Tock.app` removes its quarantine attribute. Enable **Privacy & Security → Input Monitoring** for Tock and reopen it. Preview works when access is denied.
- **Windows** — Run the x64 MSI, or extract the portable ZIP and open Tock.exe. An unsigned build may show SmartScreen. For an artifact you have verified, choose **More info → Run anyway**. The app uses the system WebView2 runtime. If the portable build cannot find it, install Microsoft's [Evergreen runtime](https://developer.microsoft.com/microsoft-edge/webview2/).

## Sounds and silence

Use **Sounds** to audition packs, set volume, select an output or import a folder or ZIP. Native manifests and Mechvibes audio sprites or individual files are supported. **Keys** controls sound categories, release sounds and modifier volume. Physical events are reduced to sound categories. Typed text is never requested or stored.

**Silence** mutes protected input and foreground apps in the list. macOS also checks mirrored displays and, on 14.2+, active audio input. Windows checks password controls exposed by UI Automation, remote sessions and presentation mode. For an unreported browser tab share, add the browser to the list. **About** lists pack authors and restores default settings.

Tock ships ten keyboards and fifteen variants, all of them real recordings: Rainy 75, Cherry MX Blue, Black, Brown and Red (ABS and PBT keycaps each), Topre Purple Hybrid, Everglide Oreo (two takes), NovelKeys Cream, Aula F75 and MAD60 HE. Variants live inside their keyboard card, so the list stays short. Everyone is credited in [CREDITS.md](CREDITS.md) with author, license and source; every pack folder keeps its own license file. Packs marked "personal use" upstream are not included, and nothing is synthesized.

The interface follows a dark matte-glass language with a single burgundy accent (#6D001A). The mascot is part of the local build only: its art is not in this repository, so a public build simply has no mascot.

## Uninstall

Quit Tock from its tray menu. On macOS, move Tock.app to Trash. On Windows, uninstall the MSI in Settings → Apps or delete the portable folder. To also remove preferences and imported packs, delete `~/Library/Application Support/Tock/` or `%APPDATA%\Tock\` respectively.

## Performance

Measured on a macOS arm64 release build: 10.66 MiB app bundle, ~75 MB RSS at idle with the panel not created, 0% CPU at idle, and 2.66 ms p95 internal queue-to-PCM latency. The idle-memory target was revised from 45 MB to 90 MB after measurement; details and further optimisation ideas are in [docs/perf.md](docs/perf.md).

## Development

Install stable Rust, Node 22 and the native Tauri prerequisites for your platform. On macOS, install the Xcode command line tools. On Windows, install the MSVC C++ build tools and Windows SDK.

```sh
npm ci
npm run tauri dev
npm run check
npm run build
cargo check --locked
cargo test --locked
```

With the Rust Tauri CLI installed, `cargo tauri dev` is also supported. The CI builds arm64 and x64 macOS ZIPs plus Windows x64 MSI and portable ZIP. A matching version tag publishes all four artifacts after the matrix passes.

[Specification](SPEC.md) · [Task reports](docs/progress.md) · [Manual QA](docs/manual-qa.md) · [License](LICENSE)
