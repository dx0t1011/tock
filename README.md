# Tock

Mechanical keyboard sounds for macOS and Windows, in a liquid-glass popover. Free, open source, no Apple Developer account, no telemetry.

**Status: v0.1 in development.** See [SPEC.md](SPEC.md) and [TASKS.md](TASKS.md).

## Why

You type on a laptop keyboard but miss the sound of a real one. Tock plays a click for every keystroke, works from the menu bar, and gets out of the way.

## Features (target)

- Menu bar / system tray app with a glass popover.
- 8+ bundled sound packs (openly licensed) plus import of your own and Mechvibes packs.
- Automatic silence in password fields, calls and screen sharing.
- Low latency (<10 ms), low memory (target ≤45 MB idle), zero CPU when idle.
- Windows 10/11 and macOS 13+. Linux not planned for v0.1.

## Install

Releases will appear on GitHub Releases. macOS builds are ad-hoc signed: first launch needs right-click → Open, or `xattr -d com.apple.quarantine /Applications/Tock.app`.

## Licenses

The app is MIT. Bundled sound packs keep their own licenses — see `CREDITS.md` once packs land.
