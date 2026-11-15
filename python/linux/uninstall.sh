#!/bin/sh
# Removes the program. Your data is kept (records, settings).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/app.conf"
PREFIX="${PREFIX:-$HOME/.local}"
APPDIR="$PREFIX/opt/$APP_ID"
DESKTOP="$PREFIX/share/applications/$APP_ID.desktop"
rm -rf "$APPDIR"
# The Godot version uses the same command and menu-entry names; only remove them if they open this one.
[ -L "$PREFIX/bin/$APP_ID" ] && case "$(readlink "$PREFIX/bin/$APP_ID")" in
    "$APPDIR/"*) rm -f "$PREFIX/bin/$APP_ID" ;;
esac
if [ -f "$DESKTOP" ] && grep -q "$APPDIR/" "$DESKTOP"; then
    rm -f "$DESKTOP" "$PREFIX/share/icons/hicolor/${ICON_SIZE}x${ICON_SIZE}/apps/$APP_ID.png"
fi
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true
echo "$APP_TITLE removed."
echo "Its data is still in ${XDG_DATA_HOME:-$HOME/.local/share}/ (the app's own folder; delete it yourself to wipe it)."
