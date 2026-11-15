#!/bin/sh
# Build the self-contained Linux download: dist/<APP_ID>-<version>-linux-<arch>.tar.gz
# Build machine needs python3 with tkinter (Fedora: sudo dnf install python3-tkinter) and internet for pip.
# No admin rights. The people using the app need nothing installed.
set -e
cd "$(dirname "$0")/.."                       # the app folder
. linux/app.conf

# one version: version.py (VERSION) if the app has it, else APP_VERSION in the entry script
VERSION="$(python3 - "$ENTRY" <<'PY'
import pathlib, re, sys
sys.path.insert(0, ".")
try:
    from version import VERSION
    print(VERSION)
except ImportError:
    m = re.search(r'APP_VERSION\s*=\s*"([^"]+)"', pathlib.Path(sys.argv[1]).read_text())
    print(m.group(1) if m else "0.0.0")
PY
)"
ARCH="$(uname -m)"
OUT="dist/$APP_ID-$VERSION-linux-$ARCH"

# a clean, throw-away build environment, so nothing from your own setup leaks in
python3 -m venv build/venv
build/venv/bin/pip install --quiet --upgrade pip
build/venv/bin/pip install --quiet -r requirements.txt pyinstaller
build/venv/bin/pip freeze > linux/requirements.lock          # exactly what went into this build

rm -rf build/pyi "dist/$APP_ID" "$OUT" "$OUT.tar.gz"
# shellcheck disable=SC2086
build/venv/bin/pyinstaller --noconfirm --clean --windowed --name "$APP_ID" \
    --workpath build/pyi --specpath build/pyi --distpath dist \
    --paths . --collect-all customtkinter --hidden-import PIL._tkinter_finder \
    --add-data "$PWD/icons:icons" --add-data "$PWD/icon.png:." \
    $PYI_EXTRA "$ENTRY"

if [ "$SELFTEST" = "yes" ]; then
    echo "== self-test of the built app"
    "dist/$APP_ID/$APP_ID" --selftest
fi

# assemble the download: the app, a no-admin installer, and the settings the installer reads
mkdir -p "$OUT"
cp -R "dist/$APP_ID" "$OUT/app"
cp linux/install.sh linux/uninstall.sh linux/app.conf icon.png "$OUT/"
chmod +x "$OUT/install.sh" "$OUT/uninstall.sh"
tar -C dist -czf "$OUT.tar.gz" "$(basename "$OUT")"
echo "Built $OUT.tar.gz ($(du -h "$OUT.tar.gz" | cut -f1))"
