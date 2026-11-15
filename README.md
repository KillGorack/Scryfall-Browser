# Scryfall Browser

A desktop card browser for Magic: The Gathering. Search [Scryfall](https://scryfall.com) with its normal
syntax (`t:dragon c:r`, `"lightning bolt"`, `set:lea` ...), see the results as a grid of card images,
build a decklist, and print proxy sheets for personal play.

The same app is here twice:

| Folder | Version | Toolkit | Status |
|---|---|---|---|
| [`godot/`](godot/) | 0.3.0 | Godot 4.7 | **Current.** This is the installed one. |
| [`python/`](python/) | 0.1.0 | Python + customtkinter | The original. Kept for reference. |

On its first run, the Godot version imports the Python version's preferences (theme, font size, sort,
print settings).

## Godot version

### Install from a download

Unpack `scryfall-browser-godot-<version>-linux-x86_64.tar.gz` and run its installer. You don't need
admin rights or Godot:

```
tar xzf scryfall-browser-godot-0.3.0-linux-x86_64.tar.gz
cd scryfall-browser-godot-0.3.0-linux-x86_64
./install.sh
```

This puts the app in `~/.local/opt/scryfall-browser-godot`, adds the `scryfall-browser` command, and
adds the menu entry.

- **Upgrade:** run a newer download's `install.sh`.
- **Uninstall:** run `./uninstall.sh` from the download folder.
- Your data in `~/.local/share/ScryfallBrowserGodot` is never touched by either.

### Build from source

You need Godot 4.7 (the `godot` command) and its export templates (Editor > Manage Export Templates).

```
git clone git@github.com:KillGorack/Scryfall-Browser.git
cd Scryfall-Browser
sh godot/linux/build_linux.sh
sh godot/dist/scryfall-browser-godot-0.3.0-linux-x86_64/install.sh
```

The version comes from `config/version` in `godot/project.godot`.

## Python version

It is kept as source and isn't installed. Run it from source:

```
cd python
pip install -r requirements.txt
python3 main.py
```

Build a self-contained download (`python/dist/scryfall-browser-<version>-linux-<arch>.tar.gz`):

```
sh python/linux/build_linux.sh
```

The build machine needs `python3` with tkinter (Fedora: `sudo dnf install python3-tkinter`).

## Scryfall API use

Both versions follow the [Scryfall API rules](https://scryfall.com/docs/api):

- They send an accurate User-Agent and Accept header.
- They space API calls at least 100 ms apart.
- They show card images whole, never cropped or altered.
- They cache images on disk so each one is fetched only once.

No Scryfall data or card images are stored in this repository.

## Notices

Scryfall Browser is unofficial Fan Content permitted under the
[Fan Content Policy](https://company.wizards.com/en/legal/fancontentpolicy). Not approved/endorsed by
Wizards. Portions of the materials used are property of Wizards of the Coast. ©Wizards of the Coast LLC.

Print sheets are for personal play only. They are not for sale and not for use in sanctioned events.

Card data and images are provided by [Scryfall](https://scryfall.com). This project is not affiliated
with or endorsed by Scryfall.

The interface icons are from [Lucide](https://lucide.dev) (ISC License).
