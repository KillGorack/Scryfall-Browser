#!/bin/sh
# Removes the program, its command and its menu entry. Your data is kept.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/app.conf"
PREFIX="${PREFIX:-$HOME/.local}"
DESKTOP="$PREFIX/share/applications/$APP_ID.desktop"

rm -rf "$PREFIX/opt/$APP_DIR"
# remove the command and menu entry only if they belong to this (Godot) version
[ -L "$PREFIX/bin/$APP_ID" ] && case "$(readlink "$PREFIX/bin/$APP_ID")" in
    "$PREFIX/opt/$APP_DIR/"*) rm -f "$PREFIX/bin/$APP_ID" ;;
esac
[ -f "$DESKTOP" ] && grep -q "$PREFIX/opt/$APP_DIR/" "$DESKTOP" && rm -f "$DESKTOP"
rm -f "$PREFIX/share/icons/hicolor/${ICON_SIZE}x${ICON_SIZE}/apps/$APP_ID.png"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true

echo "$APP_TITLE (Godot) removed."
echo "Its data is still in ${XDG_DATA_HOME:-$HOME/.local/share}/$DATA_DIR (delete it yourself to wipe it)."
