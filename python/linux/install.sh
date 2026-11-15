#!/bin/sh
# Per-user install: no admin, no sudo. Copies the app under ~/.local and adds a menu entry.
# The app's own data (records, settings) lives in ~/.local/share/<APP_NAME> and is never touched.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/app.conf"
PREFIX="${PREFIX:-$HOME/.local}"
APPDIR="$PREFIX/opt/$APP_ID"
ICON="$PREFIX/share/icons/hicolor/${ICON_SIZE}x${ICON_SIZE}/apps/$APP_ID.png"
DESKTOP="$PREFIX/share/applications/$APP_ID.desktop"

if [ ! -x "$HERE/app/$APP_ID" ]; then echo "Run this from the unpacked download folder." >&2; exit 1; fi

# replace any previous version (an upgrade); the data folder is not inside APPDIR
rm -rf "$APPDIR"
mkdir -p "$APPDIR" "$PREFIX/bin" "$(dirname "$ICON")" "$(dirname "$DESKTOP")"
cp -R "$HERE/app/." "$APPDIR/"
cp "$HERE/icon.png" "$ICON"
ln -sf "$APPDIR/$APP_ID" "$PREFIX/bin/$APP_ID"
cat > "$DESKTOP" <<DESK
[Desktop Entry]
Type=Application
Name=$APP_TITLE
Comment=$APP_COMMENT
Exec=$APPDIR/$APP_ID
Icon=$ICON
Terminal=false
Categories=$CATEGORIES
StartupWMClass=$APP_ID
DESK
chmod +x "$DESKTOP"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q "$PREFIX/share/icons/hicolor" 2>/dev/null || true

echo "Installed $APP_TITLE to $APPDIR"
echo "Open it from your applications menu, or run: $APP_ID"
