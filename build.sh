#!/bin/bash
set -euo pipefail
# Builds for this Mac's CPU (arm64 = Apple silicon, x86_64 = Intel).
# ./build.sh --release builds a universal app (arm64 + x86_64, joined with lipo) for a downloadable release.
ARCHS=("$(uname -m)")
if [[ "${1:-}" == "--release" ]]; then
  ARCHS=(arm64 x86_64)
elif [[ $# -gt 0 ]]; then
  echo "usage: $0 [--release]" >&2
  exit 2
fi

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SpaceHUD"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

SOURCES=(
  "$ROOT_DIR/Sources/SpaceHUD/Localization.swift"
  "$ROOT_DIR/Sources/SpaceHUD/SpaceMonitor.swift"
  "$ROOT_DIR/Sources/SpaceHUD/SpacePredictor.swift"
  "$ROOT_DIR/Sources/SpaceHUD/SpaceNames.swift"
  "$ROOT_DIR/Sources/SpaceHUD/InstantTriggers.swift"
  "$ROOT_DIR/Sources/SpaceHUD/SettingsStore.swift"
  "$ROOT_DIR/Sources/SpaceHUD/HUDView.swift"
  "$ROOT_DIR/Sources/SpaceHUD/HUDPanelController.swift"
  "$ROOT_DIR/Sources/SpaceHUD/SettingsWindowController.swift"
  "$ROOT_DIR/Sources/SpaceHUD/AppDelegate.swift"
  "$ROOT_DIR/Sources/SpaceHUD/main.swift"
)
ARCH_DIR="$BUILD_DIR/arch"
rm -rf "$ARCH_DIR"
mkdir -p "$ARCH_DIR"

APP_SLICES=()
PING_SLICES=()
for ARCH in "${ARCHS[@]}"; do
  echo "[1/4] Compiling Swift sources ($ARCH)..."
  swiftc \
    -O \
    -target "$ARCH-apple-macosx14.0" \
    -framework AppKit \
    -framework SwiftUI \
    -framework CoreGraphics \
    -framework Combine \
    "${SOURCES[@]}" \
    -o "$ARCH_DIR/$APP_NAME-$ARCH"
  APP_SLICES+=("$ARCH_DIR/$APP_NAME-$ARCH")

  echo "[2/4] Compiling spacehud-ping helper ($ARCH)..."
  clang -O2 -arch "$ARCH" -mmacosx-version-min=14.0 "$ROOT_DIR/Sources/ping/spacehud-ping.c" -o "$ARCH_DIR/spacehud-ping-$ARCH"
  PING_SLICES+=("$ARCH_DIR/spacehud-ping-$ARCH")
done

if [[ ${#ARCHS[@]} -gt 1 ]]; then
  echo "      Joining ${ARCHS[*]} with lipo..."
  lipo -create "${APP_SLICES[@]}" -output "$MACOS/$APP_NAME"
  lipo -create "${PING_SLICES[@]}" -output "$MACOS/spacehud-ping"
else
  cp "${APP_SLICES[0]}" "$MACOS/$APP_NAME"
  cp "${PING_SLICES[0]}" "$MACOS/spacehud-ping"
fi
rm -rf "$ARCH_DIR"
echo "      $(lipo -archs "$MACOS/$APP_NAME") (app), $(lipo -archs "$MACOS/spacehud-ping") (spacehud-ping)"

echo "[3/4] Copying app icon and languages..."
# Icon source: tools/app-icon/AppIcon.swift, rebuild with tools/app-icon/make.sh [midnight|pastel|bonglab]
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
# UI strings: English (the key) and Korean. macOS picks Korean on a Korean system, English otherwise.
cp -R "$ROOT_DIR/Resources/en.lproj" "$ROOT_DIR/Resources/ko.lproj" "$RESOURCES/"

echo "      Writing Info.plist..."
cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>ko</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>SpaceHUD</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.bong.spacehud</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SpaceHUD</string>
    <key>CFBundleDisplayName</key>
    <string>SpaceHUD</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Used to show the names of the windows open on the current desktop in the HUD.</string>
</dict>
</plist>
EOF

echo "[4/4] Signing app bundle..."
# With a fixed certificate in the login keychain, every build has the same signer, so the
# Screen Recording permission survives a rebuild. Without one the build is ad-hoc (-) signed.
SIGN_IDENTITY="${SPACEHUD_SIGN_IDENTITY:-SpaceHUD Local Signing}"
if security find-identity -p codesigning 2>/dev/null | grep -qF "\"$SIGN_IDENTITY\""; then
  echo "      identity: $SIGN_IDENTITY"
else
  echo "      identity: ad-hoc (no '$SIGN_IDENTITY' certificate: turn Screen Recording on again after each new build)"
  SIGN_IDENTITY="-"
fi
codesign --force --sign "$SIGN_IDENTITY" --identifier com.bong.spacehud.ping "$MACOS/spacehud-ping"
codesign --force --sign "$SIGN_IDENTITY" --identifier com.bong.spacehud "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
