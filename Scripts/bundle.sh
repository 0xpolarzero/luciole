#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Luciole"
BUNDLE_ID="com.polarzero.luciole"
VERSION="1.0.0"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CACHE_DIR="${TMPDIR:-/tmp}/luciole-swift-cache"

mkdir -p "$BUILD_DIR" "$CACHE_DIR"

echo "==> Building release binary..."
EXTRA_FLAGS=()
if [[ "${LUCIOLE_DISABLE_SWIFTPM_SANDBOX:-0}" == "1" ]]; then
  EXTRA_FLAGS+=(--disable-sandbox)
fi
SCRATCH_ARGS=()
if [[ -n "${LUCIOLE_SCRATCH_PATH:-}" ]]; then
  SCRATCH_ARGS+=(--scratch-path "$LUCIOLE_SCRATCH_PATH")
fi

CLANG_MODULE_CACHE_PATH="$CACHE_DIR" \
  swift build --package-path "$ROOT_DIR" -c release \
  "${EXTRA_FLAGS[@]}" "${SCRATCH_ARGS[@]}" \
  -Xswiftc -module-cache-path -Xswiftc "$CACHE_DIR"

SEARCH_ROOT="${LUCIOLE_SCRATCH_PATH:-$ROOT_DIR/.build}"
BIN_PATH="$SEARCH_ROOT/release/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  BIN_PATH="$(find "$SEARCH_ROOT" -path "*/release/$APP_NAME" -type f -perm -u+x | head -n 1)"
fi

echo "==> Generating app icon..."
swift -module-cache-path "$CACHE_DIR" "$ROOT_DIR/Scripts/generate_icon.swift" "$BUILD_DIR/AppIcon.icns"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod 755 "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$BUILD_DIR/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Scripts/luciole-power-helper" "$APP_BUNDLE/Contents/Resources/luciole-power-helper"
chmod 755 "$APP_BUNDLE/Contents/Resources/luciole-power-helper"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>fr</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing bundle..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "==> Done: $APP_BUNDLE"
ls -lh "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
