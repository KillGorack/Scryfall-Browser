#!/bin/sh
# Per-user install: no admin, no sudo. Run it from the unpacked download folder.
# Copies the app to ~/.local/opt/<APP_DIR>, adds the command and the menu entry.
# Re-running it (or a newer download's install.sh) upgrades in place.
# The app's data (~/.local/share/<DATA_DIR>) is never touched.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/app.conf"
PREFIX="${PREFIX:-$HOME/.local}"
APPDIR="$PREFIX/opt/$APP_DIR"
DESKTOP="$PREFIX/share/applications/$APP_ID.desktop"
ICON="$PREFIX/share/icons/hicolor/${ICON_SIZE}x${ICON_SIZE}/apps/$APP_ID.png"

if [ ! -x "$HERE/app/$APP_ID.x86_64" ] || [ ! -f "$HERE/app/$APP_ID.pck" ]; then
    echo "Run this from the unpacked download folder (build it with linux/build_linux.sh)." >&2
    exit 1
fi

# replace any previous version (an upgrade); the data folder is not inside APPDIR
rm -rf "$APPDIR"
mkdir -p "$APPDIR" "$PREFIX/bin" "$(dirname "$DESKTOP")" "$(dirname "$ICON")"
cp "$HERE/app/$APP_ID.x86_64" "$HERE/app/$APP_ID.pck" "$APPDIR/"
chmod +x "$APPDIR/$APP_ID.x86_64"
cp "$HERE/icon.png" "$ICON"
ln -sf "$APPDIR/$APP_ID.x86_64" "$PREFIX/bin/$APP_ID"
cat > "$DESKTOP" <<DESK
[Desktop Entry]
Type=Application
Name=$APP_TITLE
Comment=$APP_COMMENT
Exec="$APPDIR/$APP_ID.x86_64"
Icon=$ICON
Terminal=false
Categories=$CATEGORIES
StartupWMClass=$WM_CLASS
DESK
chmod +x "$DESKTOP"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q "$PREFIX/share/icons/hicolor" 2>/dev/null || true
command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true

echo "Installed $APP_TITLE to $APPDIR"
echo "Open it from your applications menu, or run: $APP_ID"
