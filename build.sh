#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="MusicKeyController"
APP_BUNDLE="$SCRIPT_DIR/build/$APP_NAME.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
RESOURCES_DIR="$APP_BUNDLE/Contents/Resources"
CERT_NAME="MusicKeyController Local Signer"

RELEASE_MODE=false
if [[ "${1:-}" == "--release" ]]; then
    RELEASE_MODE=true
fi

TMP_BIN_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_BIN_DIR"' EXIT

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

swift "$SCRIPT_DIR/scripts/generate_icon.swift" "$RESOURCES_DIR/AppIcon.icns"
cp -R "$SCRIPT_DIR"/Resources/*.lproj "$RESOURCES_DIR/"

COMMON_FLAGS=(
    -O
    -framework Cocoa
    -framework Carbon
    -framework ServiceManagement
)

swiftc "${COMMON_FLAGS[@]}" \
    -target x86_64-apple-macosx14.0 \
    -o "$TMP_BIN_DIR/${APP_NAME}_x86_64" \
    "$SCRIPT_DIR"/Sources/*.swift

swiftc "${COMMON_FLAGS[@]}" \
    -target arm64-apple-macosx14.0 \
    -o "$TMP_BIN_DIR/${APP_NAME}_arm64" \
    "$SCRIPT_DIR"/Sources/*.swift

/usr/bin/lipo -create \
    "$TMP_BIN_DIR/${APP_NAME}_x86_64" \
    "$TMP_BIN_DIR/${APP_NAME}_arm64" \
    -output "$MACOS_DIR/$APP_NAME"

cp "$SCRIPT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

if [[ "$RELEASE_MODE" == "true" ]]; then
    codesign --force --deep --sign - "$APP_BUNDLE"
    echo "Signed ad-hoc ('-') for public release."
elif security find-identity -v -p codesigning | grep -qF "\"$CERT_NAME\""; then
    codesign --force --deep --sign "$CERT_NAME" "$APP_BUNDLE"
    echo "Signed with local certificate: $CERT_NAME"
else
    codesign --force --deep --sign - "$APP_BUNDLE"
    echo "Note: Signed ad-hoc ('-'). Run ./setup-signing.sh once so macOS preserves Accessibility permissions across updates."
fi

echo "Built: $APP_BUNDLE"

if [[ "$RELEASE_MODE" == "true" ]]; then
    VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$SCRIPT_DIR/Info.plist")"
    ZIP_PATH="$SCRIPT_DIR/build/${APP_NAME}-v${VERSION}-macOS-universal.zip"
    DMG_PATH="$SCRIPT_DIR/build/${APP_NAME}-v${VERSION}-macOS-universal.dmg"
    rm -f "$ZIP_PATH" "$DMG_PATH"
    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
    echo "Packaged: $ZIP_PATH"
    chmod +x "$SCRIPT_DIR/scripts/create_dmg.sh"
    "$SCRIPT_DIR/scripts/create_dmg.sh" "$APP_BUNDLE" "$DMG_PATH"
fi
