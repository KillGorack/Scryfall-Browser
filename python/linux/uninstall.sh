#!/bin/sh
# Removes the program. Your data is kept (records, settings).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/app.conf"
PREFIX="${PREFIX:-$HOME/.local}"
rm -rf "$PREFIX/opt/$APP_ID"
rm -f "$PREFIX/bin/$APP_ID" "$PREFIX/share/applications/$APP_ID.desktop" \
      "$PREFIX/share/icons/hicolor/${ICON_SIZE}x${ICON_SIZE}/apps/$APP_ID.png"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true
echo "$APP_TITLE removed."
echo "Its data is still in ${XDG_DATA_HOME:-$HOME/.local/share}/ (the app's own folder; delete it yourself to wipe it)."
