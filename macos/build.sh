#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="Tock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tock "$APP/Contents/MacOS/Tock"
cp -R ../packs "$APP/Contents/Resources/Packs"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Tock</string>
  <key>CFBundleDisplayName</key><string>Tock</string>
  <key>CFBundleIdentifier</key><string>io.github.dx0t1011.tock</string>
  <key>CFBundleExecutable</key><string>Tock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.2.0</string>
  <key>CFBundleVersion</key><string>0.2.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "built $PWD/$APP"
