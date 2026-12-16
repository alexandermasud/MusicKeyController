#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "Usage: create_dmg.sh <app-bundle-path> <output-dmg-path>" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_BUNDLE="$1"
OUTPUT_DMG="$2"
VOL_NAME="MusicKeyController"
APP_NAME="$(basename "$APP_BUNDLE")"

WORK_DIR="$(mktemp -d)"
STAGE_DIR="$WORK_DIR/stage"
MOUNT_DIR="$WORK_DIR/mount"
RW_DMG="$WORK_DIR/temp_rw.dmg"

cleanup() {
    if mount | grep -qF "$MOUNT_DIR"; then
        hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
    fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

mkdir -p "$STAGE_DIR/.background" "$MOUNT_DIR" "$(dirname "$OUTPUT_DMG")"

ditto "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME"
ln -s /Applications "$STAGE_DIR/Applications"
swift "$SCRIPT_DIR/generate_dmg_bg.swift" "$STAGE_DIR/.background/background.png"

hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGE_DIR" \
    -fs HFS+ \
    -format UDRW \
    -ov "$RW_DMG" >/dev/null

hdiutil attach \
    -readwrite \
    -noverify \
    -noautoopen \
    -mountpoint "$MOUNT_DIR" \
    "$RW_DMG" >/dev/null

osascript <<EOF >/dev/null 2>&1 || true
tell application "Finder"
    set dmgRoot to (POSIX file "$MOUNT_DIR") as alias
    open dmgRoot
    set win to container window of dmgRoot
    set current view of win to icon view
    set toolbar visible of win to false
    set statusbar visible of win to false
    set bounds of win to {200, 200, 760, 560}
    set opts to icon view options of win
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set background picture of opts to (POSIX file "$MOUNT_DIR/.background/background.png") as alias
    set position of item "$APP_NAME" of dmgRoot to {145, 170}
    set position of item "Applications" of dmgRoot to {415, 170}
    close win
    open dmgRoot
    update dmgRoot without registering applications
    delay 1
    close win
end tell
EOF

sync
hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force >/dev/null

rm -f "$OUTPUT_DMG"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$OUTPUT_DMG" >/dev/null

echo "Packaged DMG: $OUTPUT_DMG"
