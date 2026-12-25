#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-release}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_DIR="$ROOT_DIR/dist/SkyRide.app"
DMG_PATH="$ROOT_DIR/dist/SkyRide.dmg"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_PNG="$ROOT_DIR/Assets/skyride_icon_1024.png"
ICON_ICNS="$ROOT_DIR/Assets/SkyRide.icns"

echo "Building SkyRide ($CONFIG)..."
cd "$ROOT_DIR"
swift build -c "$CONFIG"

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/SkyRide"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/SkyRide"
cp "$ROOT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
chmod +x "$MACOS_DIR/SkyRide"

# Build .icns from 1024x1024 PNG if present
if [ -f "$ICON_PNG" ]; then
    if [ ! -f "$ICON_ICNS" ] || [ "$ICON_PNG" -nt "$ICON_ICNS" ]; then
        echo "Generating SkyRide.icns..."
        ICONSET="$(mktemp -d)/SkyRide.iconset"
        mkdir -p "$ICONSET"
        sips -z 16 16     "$ICON_PNG" --out "$ICONSET/icon_16x16.png"      >/dev/null
        sips -z 32 32     "$ICON_PNG" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
        sips -z 32 32     "$ICON_PNG" --out "$ICONSET/icon_32x32.png"      >/dev/null
        sips -z 64 64     "$ICON_PNG" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
        sips -z 128 128   "$ICON_PNG" --out "$ICONSET/icon_128x128.png"    >/dev/null
        sips -z 256 256   "$ICON_PNG" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
        sips -z 256 256   "$ICON_PNG" --out "$ICONSET/icon_256x256.png"    >/dev/null
        sips -z 512 512   "$ICON_PNG" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
        sips -z 512 512   "$ICON_PNG" --out "$ICONSET/icon_512x512.png"    >/dev/null
        sips -z 1024 1024 "$ICON_PNG" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
        iconutil -c icns "$ICONSET" -o "$ICON_ICNS"
        rm -rf "$(dirname "$ICONSET")"
    fi
    cp "$ICON_ICNS" "$RESOURCES_DIR/SkyRide.icns"
fi

if [ -f "$ROOT_DIR/Assets/orb_core.png" ]; then
    cp "$ROOT_DIR/Assets/orb_core.png" "$RESOURCES_DIR/orb_core.png"
fi
for sprite in "$ROOT_DIR/Assets"/mascot_*.png; do
    [ -f "$sprite" ] && cp "$sprite" "$RESOURCES_DIR/$(basename "$sprite")"
done

# Sign with Developer ID (for distribution/notarization) or Apple Development (stable local TCC)
# when available; fall back to ad-hoc signing for users building without a certificate.
SIGN_ID="${CODESIGN_IDENTITY:-}"
if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1 || true)"
fi
if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1 || true)"
fi
if [ -n "$SIGN_ID" ]; then
    echo "Signing with: $SIGN_ID"
    if [[ "$SIGN_ID" == "Developer ID Application:"* ]]; then
        codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" --identifier "com.skyride.assistant" "$APP_DIR"
    else
        codesign --force --deep --sign "$SIGN_ID" --identifier "com.skyride.assistant" "$APP_DIR"
    fi
else
    codesign --force --deep --sign - --identifier "com.skyride.assistant" "$APP_DIR" >/dev/null 2>&1 || true
fi

echo "Built bundle: $APP_DIR"

# Create drag-to-install DMG when building release
if [ "$CONFIG" = "release" ] && [ "${SKIP_DMG:-0}" != "1" ]; then
    echo "Packaging SkyRide.dmg..."
    DMG_STAGE="$(mktemp -d)/skyride-dmg"
    mkdir -p "$DMG_STAGE"
    cp -R "$APP_DIR" "$DMG_STAGE/SkyRide.app"
    ln -s /Applications "$DMG_STAGE/Applications"
    rm -f "$DMG_PATH"
    hdiutil create -volname "SkyRide" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
    rm -rf "$DMG_STAGE"
    if [[ "${SIGN_ID:-}" == "Developer ID Application:"* ]]; then
        codesign --force --timestamp --sign "$SIGN_ID" "$DMG_PATH"
        if [ -n "${NOTARY_PROFILE:-}" ]; then
            echo "Notarizing and stapling SkyRide.dmg..."
            xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
            xcrun stapler staple "$DMG_PATH"
        fi
    fi
    echo "Built DMG: $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"
fi
