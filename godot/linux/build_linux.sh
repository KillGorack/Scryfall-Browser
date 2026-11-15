#!/bin/sh
# Build the self-contained Linux download: dist/<APP_DIR>-<version>-linux-<arch>.tar.gz
# The build machine needs Godot 4.7 (the `godot` command) and its export templates
# (Godot editor: Editor > Manage Export Templates). No admin rights.
# The people using the app need nothing installed.
set -e
cd "$(dirname "$0")/.."                       # the Godot project folder
. linux/app.conf

command -v godot >/dev/null 2>&1 || { echo "The godot command is not on PATH." >&2; exit 1; }

# one version: config/version in project.godot
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
[ -n "$VERSION" ] || { echo "No config/version in project.godot." >&2; exit 1; }
ARCH="$(uname -m)"
NAME="$APP_DIR-$VERSION-linux-$ARCH"
OUT="dist/$NAME"

echo "== Building $APP_TITLE $VERSION"
rm -rf build "$OUT" "$OUT.tar.gz"
mkdir -p build dist

# a fresh clone has no .godot/ import cache yet; build it before exporting
godot --headless --path . --import >/dev/null 2>&1 || true
godot --headless --path . --export-release "$PRESET" "build/$APP_ID.x86_64"

[ -x "build/$APP_ID.x86_64" ] && [ -f "build/$APP_ID.pck" ] \
    || { echo "Export failed: build/$APP_ID.x86_64 or .pck is missing." >&2; exit 1; }

# assemble the download: the app, a no-admin installer and uninstaller, and their settings
mkdir -p "$OUT/app"
cp "build/$APP_ID.x86_64" "build/$APP_ID.pck" "$OUT/app/"   # the .pck must keep the program's base name
cp linux/install.sh linux/uninstall.sh linux/app.conf "$OUT/"
cp assets/icon.png "$OUT/icon.png"
chmod +x "$OUT/install.sh" "$OUT/uninstall.sh" "$OUT/app/$APP_ID.x86_64"
tar -C dist -czf "$OUT.tar.gz" "$NAME"

echo "Built $OUT.tar.gz ($(du -h "$OUT.tar.gz" | cut -f1))"
echo "Install it:  sh $OUT/install.sh"
