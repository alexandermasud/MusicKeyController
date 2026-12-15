#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="MusicKeyController"
DEST_APP="/Applications/$APP_NAME.app"

"$SCRIPT_DIR/build.sh"

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    echo "Avslutar pågående $APP_NAME..."
    pkill -x "$APP_NAME" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5; do
        if ! pgrep -x "$APP_NAME" >/dev/null 2>&1; then
            break
        fi
        sleep 0.2
    done
fi

rm -rf "$DEST_APP"
ditto "$SCRIPT_DIR/build/$APP_NAME.app" "$DEST_APP"

echo "Installerad i $DEST_APP. Startar appen..."
open "$DEST_APP"
