#!/bin/sh
# Install the exported Godot build (build/) for this user and make it THE Scryfall Browser:
# the menu entry and the `scryfall-browser` command point here. No sudo.
# The Python version's program folder (~/.local/opt/scryfall-browser) is left alone; its old menu entry is kept
# there as scryfall-browser.desktop.python, so going back is:  cp that file ~/.local/share/applications/scryfall-browser.desktop
# App data (~/.local/share/ScryfallBrowserGodot) is never touched.
# Re-run after every export to update.
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$HERE/build"
PREFIX="${PREFIX:-$HOME/.local}"
APPDIR="$PREFIX/opt/scryfall-browser-godot"
DESKTOP="$PREFIX/share/applications/scryfall-browser.desktop"
ICON="$PREFIX/share/icons/hicolor/128x128/apps/scryfall-browser.png"
PY_APPDIR="$PREFIX/opt/scryfall-browser"

[ -x "$BUILD/Scryfall Browser.x86_64" ] && [ -f "$BUILD/Scryfall Browser.pck" ] || { echo "Export the Linux build into build/ first." >&2; exit 1; }

# keep the Python version's menu entry, once
if [ -f "$DESKTOP" ] && grep -q "$PY_APPDIR/" "$DESKTOP" && [ -d "$PY_APPDIR" ] && [ ! -f "$PY_APPDIR/scryfall-browser.desktop.python" ]; then
	cp "$DESKTOP" "$PY_APPDIR/scryfall-browser.desktop.python"
fi

rm -rf "$APPDIR"
mkdir -p "$APPDIR" "$PREFIX/bin" "$(dirname "$DESKTOP")" "$(dirname "$ICON")"
# the .pck must sit next to the program with the same base name
cp "$BUILD/Scryfall Browser.x86_64" "$APPDIR/scryfall-browser.x86_64"
cp "$BUILD/Scryfall Browser.pck" "$APPDIR/scryfall-browser.pck"
chmod +x "$APPDIR/scryfall-browser.x86_64"
cp "$HERE/assets/icon.png" "$ICON"
ln -sf "$APPDIR/scryfall-browser.x86_64" "$PREFIX/bin/scryfall-browser"
cat > "$DESKTOP" <<DESK
[Desktop Entry]
Type=Application
Name=Scryfall Browser
Comment=Browse Magic: The Gathering cards from Scryfall
Exec="$APPDIR/scryfall-browser.x86_64"
Icon=$ICON
Terminal=false
Categories=Game;
StartupWMClass=Scryfall Browser
DESK
chmod +x "$DESKTOP"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/share/applications" 2>/dev/null || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q "$PREFIX/share/icons/hicolor" 2>/dev/null || true
command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 >/dev/null 2>&1 || true
echo "Installed to $APPDIR"
echo "Menu entry and the scryfall-browser command now open the Godot version."
