#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

BIN=.build/release/Tock
APP=build/Tock.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Tock"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/Packs "$APP/Contents/Resources/Packs"
cp -R Resources/Mascot "$APP/Contents/Resources/Mascot"
if [ -f "/Users/mishkaskill2007/Desktop/Klats/build/Klats.app/Contents/Resources/AppIcon.icns" ]; then
  cp "/Users/mishkaskill2007/Desktop/Klats/build/Klats.app/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - --identifier io.github.dx0t1011.tock \
  -r='designated => identifier "io.github.dx0t1011.tock"' "$APP"
echo "built $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Tock || true
  rm -rf /Applications/Tock.app
  cp -R "$APP" /Applications/Tock.app
  echo "installed /Applications/Tock.app"
fi
