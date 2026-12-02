#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# TOCK_ARCH=arm64|x86_64 собирает под конкретную архитектуру (нужно в CI).
ARCH_ARGS=()
if [ -n "${TOCK_ARCH:-}" ]; then
  ARCH_ARGS=(--arch "$TOCK_ARCH")
fi

swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}

BIN=$(swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)/Tock
APP=build/Tock.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Tock"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Общий каталог записей: packs/ в корне репозитория
if [ -d ../packs ]; then
  cp -R ../packs "$APP/Contents/Resources/Packs"
fi

# Локальные паки (личные лицензии) — тоже только локальная сборка
if [ -d Resources/Packs-Local ]; then
  cp -R Resources/Packs-Local "$APP/Contents/Resources/Packs-Local"
fi

# Картинки маскота — только локальная сборка, в публичный репозиторий не попадают
if [ -d Resources/Mascot ]; then
  cp -R Resources/Mascot "$APP/Contents/Resources/Mascot"
fi

# Иконка собирается из AppIcon.png, внешние файлы не нужны
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
  ICONSET=$(mktemp -d)/Tock.iconset
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - --identifier io.github.dx0t1011.tock \
  -r='designated => identifier "io.github.dx0t1011.tock"' "$APP"
echo "built $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Tock || true
  sleep 1
  rm -rf /Applications/Tock.app
  cp -R "$APP" /Applications/Tock.app
  /usr/bin/codesign --verify --deep --strict /Applications/Tock.app
  touch /Applications/Tock.app
  echo "installed /Applications/Tock.app"
fi
