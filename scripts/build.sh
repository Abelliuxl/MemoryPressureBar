#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MemoryPressureBar"
BUILD_DIR="$PROJECT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICONSET_DIR="$PROJECT_DIR/Resources/AppIcon.iconset"
ICON_FILE="$PROJECT_DIR/Resources/AppIcon.icns"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$PROJECT_DIR/Resources"

python3 "$PROJECT_DIR/scripts/generate_icon.py" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ICON_FILE"

arch="$(uname -m)"
SWIFTC="${SWIFTC:-$(xcrun --find swiftc)}"
SDKROOT="${SDKROOT:-$(xcrun --show-sdk-path)}"
"$SWIFTC" \
  -sdk "$SDKROOT" \
  -target "$arch-apple-macos13.0" \
  -Osize \
  -whole-module-optimization \
  -framework AppKit \
  -framework ServiceManagement \
  "$PROJECT_DIR"/Sources/MemoryPressureBar/*.swift \
  -o "$MACOS_DIR/$APP_NAME"

cp "$PROJECT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ICON_FILE" "$RESOURCES_DIR/AppIcon.icns"
plutil -lint "$CONTENTS_DIR/Info.plist" >/dev/null

if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$APP_DIR" >/dev/null
fi

echo "Built $APP_DIR"
