"""
Scryfall Browser  —  a look-only card browser (Dave-Standard look)
==================================================================
Search Scryfall with its normal syntax (t:dragon c:r, "lightning bolt", set:lea ...),
see the results as a grid of card images, click one for the details.

Layout: card grid panel | detail panel, and a toolbar underneath (search, note, theme).
Shortcuts: Ctrl+F search · Ctrl+B details · Ctrl +/-/0 zoom · Esc clears the search.

Scryfall rules followed (https://scryfall.com/docs/api): accurate User-Agent + Accept
headers, at most ~10 API requests a second, images shown whole (never cropped or altered),
images cached on disk so they are fetched once.

Run:  python main.py     (needs customtkinter, pillow)
"""

import json
import queue
import threading
import time
import tkinter as tk
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import dave_theme as ui         # first: it prepares ~/.fonts before customtkinter is imported
import customtkinter as ctk     # noqa: E402
from PIL import Image           # noqa: E402
from dave_theme import C, GUTTER

import decklist
from printwin import PrintItem, PrintWindow
from sheets import PdfUnavailable, SheetLayout, SheetSettings, write_pdf
from version import APP_NAME, APP_TITLE, APP_VERSION

API = "https://api.scryfall.com"
USER_AGENT = f"{APP_NAME}/{APP_VERSION}"
CACHE = ui.app_dir(APP_NAME) / "cache"
OLD_DECK_FILE = ui.app_dir(APP_NAME) / "deck.json"          # v0.1: a single deck
DECKS_FILE = ui.app_dir(APP_NAME) / "decks.json"
SIDEBAR_W = 300                     # default; drag the edge to change (saved), within these limits
SIDEBAR_MIN, SIDEBAR_MAX = 230, 560
KEEP = ("id", "name", "set", "set_name", "collector_number", "rarity", "image_uris", "card_faces", "scryfall_uri",
        "prices", "legalities", "type_line", "mana_cost", "oracle_text", "flavor_text", "power", "toughness",
        "loyalty", "artist", "layout")

CELL_W, CELL_H = 146, 204           # Scryfall "small" image size
DETAIL_W = 340


# --------------------------------------------------------------------------- API
_api_lock = threading.Lock()
_last_call = [0.0]


def api_get(url: str) -> dict:
    """GET JSON from api.scryfall.com, spaced >= 100 ms apart (their limit is ~10/s)."""
    with _api_lock:
        wait = 0.11 - (time.monotonic() - _last_call[0])
        if wait > 0:
            time.sleep(wait)
        _last_call[0] = time.monotonic()
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json;q=0.9,*/*;q=0.8"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        try:
            return json.loads(e.read().decode("utf-8"))      # Scryfall error object has "details"
        except (ValueError, OSError):
            return {"object": "error", "details": f"HTTP {e.code}"}


def api_post(url: str, body: dict) -> dict:
    """POST JSON (used by /cards/collection), under the same rate limit as api_get."""
    with _api_lock:
        wait = 0.11 - (time.monotonic() - _last_call[0])
        if wait > 0:
            time.sleep(wait)
        _last_call[0] = time.monotonic()
    req = urllib.request.Request(url, json.dumps(body).encode("utf-8"), method="POST", headers={
        "User-Agent": USER_AGENT, "Accept": "application/json;q=0.9,*/*;q=0.8", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        try:
            return json.loads(e.read().decode("utf-8"))
        except (ValueError, OSError):
            return {"object": "error", "details": f"HTTP {e.code}"}


def search_url(query: str, order: str = "name") -> str:
    return f"{API}/cards/search?" + urllib.parse.urlencode({"q": query, "order": order, "unique": "cards"})


def cache_path(url: str) -> Path:
    return CACHE / urllib.parse.urlparse(url).path.strip("/").replace("/", "_")


def cached_image(face: dict) -> Path | None:
    """An image of this face that is already on disk (for the print preview), best size first."""
    for size in ("png", "large", "normal", "small"):
        url = image_url(face, size)
        if url and cache_path(url).exists():
            return cache_path(url)
    return None


def print_url(face: dict, small: bool = False) -> str | None:
    """The image to print: png (745x1040, ~300 dpi at card size), or large (672x936 JPEG, ~10x smaller
    in the PDF) when `small`; else the next best."""
    order = ("large", "normal") if small else ("png", "large", "normal")
    return next((u for u in (image_url(face, s) for s in order) if u), None)


def fetch_image(url: str) -> Path | None:
    """Download an image once; later calls come from the disk cache."""
    path = cache_path(url)
    if path.exists() and path.stat().st_size:
        return path
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "image/*,*/*;q=0.8"})
        with urllib.request.urlopen(req, timeout=20) as r:
            data = r.read()
        tmp = path.with_suffix(".part")
        tmp.write_bytes(data)
        tmp.replace(path)
        return path
    except (OSError, urllib.error.URLError):
        return None


def faces(card: dict) -> list[dict]:
    """Each face of the card with its own images (single-faced cards give one)."""
    if card.get("image_uris"):
        return [card]
    return [f for f in card.get("card_faces", []) if f.get("image_uris")] or [card]


def image_url(face: dict, size: str) -> str | None:
    return (face.get("image_uris") or {}).get(size)


def place_exact(widget, x, y, w, h):
    """Place at an exact size. A CTkLabel sizes itself wider than asked (and CTk's own place()
    refuses width/height), so go straight to Tk's placer."""
    k = widget._get_widget_scaling()
    tk.Place.place_configure(widget, x=round(x * k), y=round(y * k), width=round(w * k), height=round(h * k))


# --------------------------------------------------------------------------- app
class App(ctk.CTk):
    def __init__(self):
        super().__init__()
        self.settings = ui.Settings(APP_NAME)
        self.font_size = self.settings.get("font_size", ui.FONT_SIZE)
        self.title(APP_TITLE)
        self.geometry(self.settings.get("geometry", "1180x760"))
        self.minsize(760, 480)
        self.configure(fg_color=C["window"])
        try:
            self._icon = tk.PhotoImage(file=ui.HERE / "icon.png")
            self.iconphoto(True, self._icon)
        except Exception:
            pass
        ui.install_wheel(self)

        self.load_decks()
        self.cards: list[dict] = []
        self.deck_view = False              # True while the results area shows the deck instead of a search
        self.last_query = ""
        self.next_page: str | None = None
        self.query = ""
        self.total = 0
        self.selected: dict | None = None
        self.face = 0
        self.token = 0                      # bumps on every new search so stale results are dropped
        self.cells: dict[str, ctk.CTkFrame] = {}
        self.events: queue.Queue = queue.Queue()
        self.pool = ThreadPoolExecutor(max_workers=4)        # card thumbnails (many, and stale ones are skipped)
        self.fast_pool = ThreadPoolExecutor(max_workers=3)   # searches, the big picture, deck lookups, the PDF: never queued behind thumbnails
        self._cols = 0
        self._relayout_job = None

        self.grid_columnconfigure(1, weight=1)
        self.grid_rowconfigure(0, weight=1)

        # ---- deck sidebar: the cards you picked, with copies (two-click trash, right-click for more)
        self.sidebar_w = min(SIDEBAR_MAX, max(SIDEBAR_MIN, int(self.settings.get("sidebar_w", SIDEBAR_W))))
        self.sidebar = ctk.CTkFrame(self, width=self.sidebar_w, corner_radius=0, fg_color="transparent")
        self.sidebar.grid(row=0, column=0, rowspan=2, sticky="ns")
        self.sidebar.grid_propagate(False)
        self.sidebar.grid_rowconfigure(1, weight=1)
        self.sidebar.grid_columnconfigure(0, weight=1)
        # deck picker: which deck, new, rename, delete
        picker = ui.Panel(self.sidebar)
        picker.grid(row=0, column=0, sticky="ew", padx=(GUTTER, 0), pady=(GUTTER, 0))
        self.deck_select = ui.quiet_select(picker, list(self.decks), self.switch_deck, width=120)
        self.deck_select.configure(dynamic_resizing=False)      # a long deck name must not push the icons out
        self.deck_select.set(self.current)
        picker.grid_columnconfigure(0, weight=1)                # the name box stretches, the icons stay at the right
        self.deck_select.grid(row=0, column=0, sticky="ew", padx=(6, 4), pady=6)
        for i, (icn, fn, tip) in enumerate((("eye", self.toggle_deck_view,
                                             lambda: "Back to search (Ctrl+D)" if self.deck_view else "Show this deck in the results (Ctrl+D)"),
                                            ("plus", self.new_deck, "New deck (Ctrl+N)"),
                                            ("pencil", self.rename_deck, "Rename this deck"),
                                            ("trash-2", self.delete_deck, "Delete this deck"))):
            ui.icon_button(picker, icn, fn, tip).grid(row=0, column=1 + i, padx=(0, 2 if i < 3 else 6), pady=6)
        self.deck_list = ui.ItemList(
            self.sidebar, title=lambda e: f"{e['qty']}×  {e['card']['name']}", on_open=lambda e: self.open_from_deck(e["card"]),
            on_delete=self.remove_entry, menu_items=self.deck_menu, placeholder="Search deck",
            matches=lambda e, words: all(w in e["card"]["name"].lower() for w in words),
            empty_text="No cards yet. Double-click a card to add it.")
        self.deck_list.grid(row=1, column=0, sticky="nsew", padx=(GUTTER, 0), pady=(GUTTER, 0))
        self.deck_list.set_items(self.deck)
        self._deck_filter_job = None
        self.deck_list.search.bind("<KeyRelease>", lambda _e: self.deck_filter_later(), add="+")   # typing in Search deck filters the center too
        foot = ui.Panel(self.sidebar)
        foot.grid(row=2, column=0, sticky="ew", padx=(GUTTER, 0), pady=GUTTER)
        foot.grid_columnconfigure(0, weight=1)
        self.deck_total = ui.label(foot, "", bold=True)
        self.deck_total.grid(row=0, column=0, sticky="w", padx=(14, 6), pady=(10, 0))
        self.deck_clear = ui.link(foot, "Clear", self.clear_deck, tone="muted")
        self.deck_clear.grid(row=0, column=1, sticky="e", padx=(0, 14), pady=(10, 0))
        self.deck_note = ui.label(foot, "", muted=True, size=self.font_size - 2)
        self.deck_note.grid(row=1, column=0, columnspan=2, sticky="w", padx=14, pady=(0, 10))
        ui.Tooltip(foot, "Scryfall's daily price estimates in US dollars (non-foil where there is one). No guarantee.")
        self.update_total()
        if self.settings.get("deck_hidden"):
            self.sidebar.grid_remove()
        self.splitter = ui.Splitter(self, self.drag_sidebar, lambda: self.settings.__setitem__("sidebar_w", self.sidebar_w))
        self.place_splitter()

        # ---- results panel
        self.results = ui.Panel(self)
        self.results.grid(row=0, column=1, sticky="nsew", padx=GUTTER, pady=(GUTTER, 0))
        self.results.grid_columnconfigure(0, weight=1)
        self.results.grid_rowconfigure(0, weight=1)
        self.scroll = ui.scroll_frame(self.results, bar_width=8, track="surface")
        self.scroll.grid(row=0, column=0, sticky="nsew")
        self.scroll.grid_columnconfigure(0, weight=0)      # scroll_frame stretches column 0; the grid must not
        self.scroll.bind("<Configure>", lambda _e: self.relayout_later(), add="+")

        # ---- detail panel
        self.detail = ui.Panel(self, width=DETAIL_W)
        self.detail.grid(row=0, column=2, sticky="ns", padx=(0, GUTTER), pady=(GUTTER, 0))
        self.detail.grid_propagate(False)
        self.detail.grid_columnconfigure(0, weight=1)
        self.detail.grid_rowconfigure(0, weight=1)
        self.detail_scroll = ui.scroll_frame(self.detail, bar_width=8, track="surface")
        self.detail_scroll.grid(row=0, column=0, sticky="nsew")
        if self.settings.get("details_hidden"):
            self.detail.grid_remove()

        # ---- toolbar:  search | note | more, details | theme
        bar = self.bar = ui.Toolbar(self)
        bar.grid(row=1, column=1, columnspan=2, sticky="ew", padx=GUTTER, pady=GUTTER)
        bar.add(ui.icon_button(bar, "panel-left", self.toggle_deck,
                               lambda: "Show deck (Ctrl+B)" if not self.sidebar.winfo_ismapped() else "Hide deck (Ctrl+B)"))
        self.search = ui.search_entry(bar, "Search cards  (t:dragon c:r, “lightning bolt”, set:lea)", width=340)
        self.search.bind("<Return>", lambda _e: self.run_search(self.search.get()) if self.search.get().strip() else self.clear_results())
        self.search.bind("<Escape>", lambda _e: self.clear_search())
        bar.add(self.search)
        self.sort = ui.quiet_select(bar, ["Name", "Price", "Released", "Color", "Rarity", "Mana value"],
                                    lambda _v: self.run_search(self.query) if self.query else None, width=130)
        self.sort.set(self.settings.get("sort", "Name"))
        bar.add(self.sort)
        bar.stretch()
        self.more = ui.link(bar, "Load more", self.load_more)
        bar.add(self.more)
        self.more.grid_remove()
        bar.add(ui.icon_button(bar, "clipboard-paste", self.paste_deck,
                               "Load a deck from the clipboard (Ctrl+Shift+V): copy a deck list from MOXGATE, Moxfield…"))
        bar.add(ui.icon_button(bar, "printer", self.open_print, "Print sheets: the deck as a PDF (Ctrl+P)"))
        bar.add(ui.icon_button(bar, "panel-right", self.toggle_details,
                               lambda: "Show details (Ctrl+I)" if not self.detail.winfo_ismapped()
                               else "Hide details (Ctrl+I)"))
        bar.divider()
        self.theme_btn = ui.icon_button(bar, self.theme_icon(), self.toggle_theme,
                                        lambda: "Light theme" if self.is_dark() else "Dark theme")
        bar.add(self.theme_btn, last=True)

        # ---- shortcuts
        self.bind("<Control-f>", lambda _e: self.focus_search())
        self.bind("<Control-b>", lambda _e: self.toggle_deck())
        self.bind("<Control-i>", lambda _e: self.toggle_details())
        self.bind("<Control-p>", lambda _e: self.open_print())
        self.bind("<Control-n>", lambda _e: self.new_deck())
        self.bind("<Control-d>", lambda _e: self.toggle_deck_view())
        self.bind("<Control-V>", lambda _e: self.paste_deck())
        self.bind("<Control-Shift-v>", lambda _e: self.paste_deck())
        for key, step in (("plus", 1), ("equal", 1), ("KP_Add", 1), ("minus", -1),
                          ("KP_Subtract", -1), ("Key-0", 0)):
            self.bind(f"<Control-{key}>", lambda _e, s=step: self.zoom(s))
        self.protocol("WM_DELETE_WINDOW", self.close)

        self.after(60, self.pump)
        self.render_detail()
        self.show_welcome()
        self.after(200, self.search.focus)

    # ---------------------------------------------------------------- searching
    def run_search(self, query: str):
        query = query.strip()
        if not query:
            return
        self.query = self.last_query = query
        self.deck_view = False
        self.settings["sort"] = self.sort.get()
        self.token += 1
        self.cards, self.next_page, self.selected = [], None, None
        self.more.grid_remove()
        self.show_message("Searching…")
        self.render_detail()
        self.bar.note("Searching…", ms=0)
        order = {"Name": "name", "Price": "usd", "Released": "released", "Color": "color",
                 "Rarity": "rarity", "Mana value": "cmc"}[self.sort.get()]
        self.fetch_page(search_url(query, order), self.token, first=True)

    def load_more(self):
        if self.next_page:
            url, self.next_page = self.next_page, None
            self.more.grid_remove()
            self.bar.note("Loading…", ms=0)
            self.fetch_page(url, self.token, first=False)

    def fetch_page(self, url: str, token: int, first: bool):
        def work():
            try:
                data = api_get(url)
            except (urllib.error.URLError, OSError) as e:
                data = {"object": "error", "details": f"Can't reach Scryfall ({e})"}
            self.events.put(("page", token, first, data))
        self.fast_pool.submit(work)

    def on_page(self, first: bool, data: dict):
        if data.get("object") == "error":
            if first:
                self.show_message(data.get("details", "Search failed."), error=True)
            self.bar.note(data.get("details", "Search failed.")[:90], "error", ms=6000)
            return
        new = data.get("data", [])
        self.total = data.get("total_cards", len(new))
        self.cards += new
        self.next_page = data.get("next_page") if data.get("has_more") else None
        if self.next_page:
            self.more.grid()
        self.bar.note(f"{len(self.cards)} of {self.total} cards", ms=0)
        self.build_grid()
        if first and self.cards:
            self.select(self.cards[0], reveal=False)

    # ------------------------------------------------------------------- grid
    def clear_grid(self):
        for w in self.scroll.winfo_children():
            w.destroy()
        self.cells = {}
        self._cols = 0
        self.scroll._parent_canvas.yview_moveto(0)      # a new set of results always starts at the top

    def show_welcome(self):
        self.show_message("Type a search below and press Enter.\n\n"
                          "Examples:   t:dragon c:r      “lightning bolt”      set:lea r:rare\n"
                          "Syntax guide: scryfall.com/docs/syntax\n\n"
                          "Enter on an empty box (or Esc twice) clears the results.")

    def show_message(self, text: str, error: bool = False):
        self.clear_grid()
        lab = ui.label(self.scroll, text, muted=not error, size=self.font_size)
        if error:
            lab.configure(text_color=C["error"])
        lab.grid(row=0, column=0, sticky="w", padx=16, pady=16)

    def build_grid(self):
        self.clear_grid()
        if not self.cards:
            self.show_message("No cards matched that search.")
            return
        for card in self.cards:
            cell = ctk.CTkFrame(self.scroll, fg_color="transparent", corner_radius=ui.RADIUS,
                                width=CELL_W + 12, height=CELL_H + 34)
            cell.grid_propagate(False)
            img = ctk.CTkLabel(cell, text="", width=CELL_W, height=CELL_H, fg_color=C["hover"],
                               corner_radius=0)      # CTkLabel pads its inner label by corner_radius a side: it clipped the image
            place_exact(img, 6, 6, CELL_W, CELL_H)
            qty = self.copies_in_deck(card) if self.deck_view else 0
            name = ctk.CTkLabel(cell, text=f"{qty}×  {card['name']}" if qty else card["name"], anchor="w", font=ui.font(self.font_size - 2),
                                text_color=C["muted"], width=CELL_W, height=18)
            place_exact(name, 6, CELL_H + 10, CELL_W, 18)
            for w in (cell, img, name):
                w.bind("<Button-1>", lambda _e, c=card: self.select(c))
                w.bind("<Double-Button-1>", lambda _e, c=card: self.add_card(c))
                w.configure(cursor="hand2")
            cell.card, cell.img = card, img
            self.cells[card["id"]] = cell
            self.load_cell_image(card, img)
        self.relayout()
        self.mark_selected()

    def load_cell_image(self, card: dict, label: ctk.CTkLabel):
        url = image_url(faces(card)[0], "small")
        if not url:
            label.configure(text=card["name"], text_color=C["muted"], wraplength=CELL_W - 20)
            return
        token = self.token

        def work():
            if token != self.token:         # a newer search replaced this grid: don't download for it
                return
            self.events.put(("cell", token, card["id"], fetch_image(url)))
        self.pool.submit(work)

    def relayout_later(self):
        if self._relayout_job:
            self.after_cancel(self._relayout_job)
        self._relayout_job = self.after(120, self.relayout)

    def relayout(self):
        self._relayout_job = None
        if not self.cells:
            return
        width = max(CELL_W, self.scroll.winfo_width())
        cols = max(1, width // (CELL_W + 12))
        if cols == self._cols:
            return
        self._cols = cols
        for i, cell in enumerate(self.cells.values()):
            cell.grid(row=i // cols, column=i % cols, padx=0, pady=0, sticky="nw")

    def mark_selected(self):
        for cid, cell in self.cells.items():
            sel = self.selected is not None and cid == self.selected["id"]
            cell.configure(fg_color=C["hover"] if sel else "transparent")
            cell.img.configure(fg_color=C["surface"] if sel else C["hover"])

    # ----------------------------------------------------------------- detail
    def select(self, card: dict, reveal: bool = True):
        """Show a card in the detail panel. A click (reveal) also opens the panel if it is hidden;
        the automatic first pick after a search or a deck load leaves it as it is."""
        self.selected, self.face = card, 0
        if reveal and not self.detail.winfo_ismapped():
            self.detail.grid()
            self.settings["details_hidden"] = False
            self.relayout_later()
        self.mark_selected()
        self.render_detail()

    def render_detail(self):
        for w in self.detail_scroll.winfo_children():
            w.destroy()
        card = self.selected
        self.detail_scroll._parent_canvas.yview_moveto(0)
        pad = 14
        if card is None:
            ui.label(self.detail_scroll, "Pick a card to see it here.", muted=True,
                     size=self.font_size).grid(row=0, column=0, sticky="w", padx=pad, pady=pad)
            return
        fs = faces(card)
        face = fs[self.face % len(fs)]
        row = 0

        self.big = ctk.CTkLabel(self.detail_scroll, text="", width=DETAIL_W - 2 * pad, height=420,
                                fg_color="transparent")
        self.big.grid(row=row, column=0, padx=pad, pady=(pad, 0))
        row += 1
        self.load_big_image(card, face)

        def line(text, bold=False, muted=False, size=None, top=0):
            nonlocal row
            lab = ctk.CTkLabel(self.detail_scroll, text=text, anchor="w", justify="left",
                               wraplength=DETAIL_W - 2 * pad - 8,
                               text_color=C["muted"] if muted else C["text_strong"],
                               font=ui.font(size or self.font_size, "bold" if bold else "normal"))
            lab.grid(row=row, column=0, sticky="w", padx=pad, pady=(top, 0))
            row += 1

        line(face.get("name", card["name"]) + (f"    {face['mana_cost']}" if face.get("mana_cost") else ""),
             bold=True, size=self.font_size + 4, top=10)
        line(face.get("type_line", card.get("type_line", "")), muted=True)
        if face.get("oracle_text"):
            line(face["oracle_text"], top=8)
        if face.get("flavor_text"):
            line(face["flavor_text"], muted=True, top=8)
        if face.get("power") is not None and face.get("toughness") is not None:
            line(f"{face['power']} / {face['toughness']}", bold=True, top=8)
        elif face.get("loyalty"):
            line(f"Loyalty {face['loyalty']}", bold=True, top=8)

        meta = [f"{card.get('set_name', '')} ({card.get('set', '').upper()}) · #{card.get('collector_number', '')} · "
                f"{card.get('rarity', '').capitalize()}"]
        if face.get("artist") or card.get("artist"):
            meta.append(f"Illustrated by {face.get('artist') or card.get('artist')}")
        if (self.entry_for(card) or {}).get("commander"):
            meta.insert(0, "Commander of your deck")
        prices = card.get("prices", {})
        shown = [f"{label} ${prices[k]}" for k, label in (("usd", "USD"), ("usd_foil", "foil")) if prices.get(k)]
        if shown:
            meta.append("   ".join(shown))
        legal = [fmt for fmt, v in card.get("legalities", {}).items()
                 if v == "legal" and fmt in ("standard", "pioneer", "modern", "legacy", "vintage", "commander", "pauper")]
        if legal:
            meta.append("Legal in " + ", ".join(legal))
        line("\n".join(meta), muted=True, size=self.font_size - 2, top=12)

        links = ctk.CTkFrame(self.detail_scroll, fg_color="transparent")
        links.grid(row=row, column=0, sticky="w", padx=pad, pady=(10, pad))
        row += 1
        if len(fs) > 1:
            ui.link(links, "Flip", self.flip).pack(side="left", padx=(0, 12))
        n = self.copies_in_deck(card)
        ui.link(links, f"Add to deck ({n} in deck)" if n else "Add to deck", lambda: self.add_card(card)).pack(side="left", padx=(0, 12))
        ui.link(links, "Open on Scryfall", lambda: webbrowser.open(card["scryfall_uri"])).pack(side="left", padx=(0, 12))
        ui.link(links, "Copy name", lambda: self.copy(card["name"]), tone="muted").pack(side="left")

    def load_big_image(self, card: dict, face: dict):
        url = image_url(face, "normal")
        if not url:
            return
        token, cid = self.token, card["id"]

        def work():
            self.events.put(("big", token, cid, fetch_image(url)))
        self.fast_pool.submit(work)

    def flip(self):
        self.face += 1
        self.render_detail()

    def copy(self, text: str):
        self.clipboard_clear()
        self.clipboard_append(text)
        self.bar.note("Copied")

    # ---------------------------------------------------------- event pump (UI thread)
    def pump(self):
        try:
            while True:
                kind, token, *rest = self.events.get_nowait()
                if token is not None and token != self.token:
                    continue
                if kind == "note":
                    self.bar.note(*rest)
                elif kind == "deck":
                    self.on_deck_loaded(*rest)
                elif kind == "pdf":
                    self.on_pdf(*rest)
                elif kind == "page":
                    self.on_page(*rest)
                elif kind == "cell":
                    cid, path = rest
                    cell = self.cells.get(cid)
                    if cell and path:
                        try:
                            with Image.open(path) as im:
                                im = im.convert("RGB")
                            cell.img.configure(image=ctk.CTkImage(im, size=(CELL_W, CELL_H)))
                        except OSError:
                            pass
                elif kind == "big":
                    cid, path = rest
                    if self.selected and self.selected["id"] == cid and path:
                        # Whole card, scaled evenly (Scryfall: never crop, stretch or alter).
                        img = ui.fit_image(path, DETAIL_W - 28, 480)
                        if img:
                            self.big.configure(image=img, height=img.cget("size")[1])
        except queue.Empty:
            pass
        self.after(60, self.pump)

    # -------------------------------------------------------- shell / theme
    def clear_search(self):
        """Esc: clear the box; Esc again (box already empty) clears the results too."""
        if self.search.get():
            self.search.delete(0, "end")
        else:
            self.clear_results()

    def clear_results(self):
        self.token += 1                     # anything still loading is dropped
        self.deck_view = False
        self.query, self.cards, self.next_page, self.selected = "", [], None, None
        self.more.grid_remove()
        self.bar.note("")
        self.show_welcome()
        self.render_detail()

    def focus_search(self):
        self.search.focus()
        self.search.select_range(0, "end")

    def is_dark(self):
        return ctk.get_appearance_mode() == "Dark"

    def theme_icon(self):
        return "sun" if self.is_dark() else "moon"   # shows the theme you'd switch to

    def toggle_theme(self):
        mode = "light" if self.is_dark() else "dark"
        ui.set_mode(mode)
        self.settings["theme"] = mode
        ui.set_icon(self.theme_btn, self.theme_icon())

    def toggle_deck_view(self):
        """The eye: show the whole deck as cards in the results area; again to go back to the last search."""
        if self.deck_view:
            self.run_search(self.last_query) if self.last_query else self.clear_results()
        else:
            self.show_deck()

    def deck_words(self) -> list[str]:
        return self.deck_list.search.get().lower().split()

    def show_deck(self):
        """The deck in the results area, narrowed by whatever is typed in Search deck."""
        self.token += 1                     # drop any search still loading
        self.deck_view = True
        self.next_page = None
        self.more.grid_remove()
        words = self.deck_words()
        entries = [e for e in self.deck if all(w in e["card"]["name"].lower() for w in words)]
        self.cards = [e["card"] for e in entries]
        n = sum(e["qty"] for e in self.deck)
        if not self.deck:
            self.show_message(f"“{self.current}” is empty.\n\nSearch for cards and double-click to add them, or paste a list (Ctrl+Shift+V).")
            self.bar.note("")
            return
        if not self.cards:
            self.show_message(f"No cards in “{self.current}” match “{self.deck_list.search.get().strip()}”.")
            self.bar.note("")
            return
        shown = f"{len(entries)} of {len(self.deck)} shown" if words else f"{n} cards ({len(self.cards)} unique)"
        self.bar.note(f"{self.current}: {shown}", ms=0)
        self.build_grid()

    def deck_filter_later(self):
        if self._deck_filter_job:
            self.after_cancel(self._deck_filter_job)
        self._deck_filter_job = self.after(250, self.deck_filter_now)

    def deck_filter_now(self):
        self._deck_filter_job = None
        if self.deck_view or self.deck_words():      # typing in Search deck brings the deck into the center
            self.show_deck()

    def open_from_deck(self, card: dict):
        """A click in the deck list: show it large on the right AND in the center (the deck, with it highlighted)."""
        if not self.deck_view:
            self.show_deck()
        self.select(card)
        self.after(200, lambda: self.scroll_to(card))

    def scroll_to(self, card: dict):
        cell = self.cells.get(card["id"])
        canvas = self.scroll._parent_canvas
        bbox = canvas.bbox("all")
        if cell and bbox and bbox[3] > 0:
            canvas.yview_moveto(max(0.0, min(1.0, (cell.winfo_y() - 8) / bbox[3])))

    def place_splitter(self):
        if self.settings.get("deck_hidden"):
            self.splitter.place_forget()
        else:
            self.splitter.place(x=self.sidebar_w, y=0, width=GUTTER, relheight=1)
            self.splitter.lift()

    def drag_sidebar(self, x: int):
        self.sidebar_w = min(SIDEBAR_MAX, max(SIDEBAR_MIN, x - GUTTER // 2))
        self.sidebar.configure(width=self.sidebar_w)
        self.place_splitter()
        self.relayout_later()

    def toggle_deck(self):
        hide = bool(self.sidebar.winfo_ismapped())
        if hide:
            self.sidebar.grid_remove()
        else:
            self.sidebar.grid()
        self.settings["deck_hidden"] = hide         # what we just did: winfo_ismapped() lags right after grid()
        self.place_splitter()
        self.relayout_later()

    # ------------------------------------------------------------------- deck
    def load_decks(self):
        """Every saved deck: {name: [entries]}. Reads decks.json, or upgrades the old single deck.json."""
        def clean(entries):
            return [e for e in entries if isinstance(e, dict) and e.get("card") and e.get("qty", 0) > 0]
        decks, current = {}, ""
        try:
            data = json.loads(DECKS_FILE.read_text(encoding="utf-8"))
            decks = {str(k): clean(v) for k, v in data.get("decks", {}).items()}
            current = data.get("current", "")
        except (OSError, ValueError, AttributeError):
            try:
                decks = {"My deck": clean(json.loads(OLD_DECK_FILE.read_text(encoding="utf-8")))}
            except (OSError, ValueError):
                pass
        if not decks:
            decks = {"My deck": []}
        self.decks = decks
        self.current = current if current in decks else next(iter(decks))
        self.deck = self.decks[self.current]

    def unique_name(self, wanted: str, ignore: str = "") -> str:
        name, n = wanted.strip() or "Deck", 2
        while name in self.decks and name != ignore:
            name, n = f"{wanted.strip() or 'Deck'} {n}", n + 1
        return name

    def switch_deck(self, name: str):
        if name not in self.decks:
            return
        self.current, self.deck = name, self.decks[name]
        self.settings["deck"] = name
        self.deck_select.configure(values=list(self.decks))
        self.deck_select.set(name)
        if self.deck_list.search.get():
            self.deck_list.search.delete(0, "end")
        self.deck_list.selected = None
        self.deck_list.set_items(self.deck)
        self.update_total()
        self.save_decks()
        self.render_detail()
        if self.deck_view:
            self.show_deck()
        self.bar.note(f"Deck: {name}")

    def new_deck(self, name: str | None = None) -> str | None:
        if name is None:
            name = ui.prompt(self, "New deck", "Name", value=self.unique_name("Deck"), ok="Create")
        if not name or not name.strip():
            return None
        name = self.unique_name(name)
        self.decks[name] = []
        self.switch_deck(name)
        return name

    def rename_deck(self):
        name = ui.prompt(self, "Rename deck", "Name", value=self.current)
        if not name or not name.strip() or name.strip() == self.current:
            return
        new = self.unique_name(name, ignore=self.current)
        self.decks = {(new if k == self.current else k): v for k, v in self.decks.items()}
        self.current = new
        self.switch_deck(new)

    def delete_deck(self):
        n = sum(e["qty"] for e in self.deck)
        if not ui.ask(self, "Delete deck?", f"“{self.current}” ({n} cards) will be removed. "
                      "This can't be undone.", "Delete", danger=True):
            return
        gone = self.current
        del self.decks[gone]
        if not self.decks:
            self.decks["My deck"] = []
        self.switch_deck(next(iter(self.decks)))
        self.bar.note(f"Deleted “{gone}”")

    def clear_deck(self):
        n = sum(e["qty"] for e in self.deck)
        if not n:
            return
        if ui.ask(self, "Clear deck?", f"Remove all {n} cards from “{self.current}”? The deck itself stays.",
                  "Clear", danger=True):
            self.deck.clear()
            self.deck_list.selected = None
            self.deck_list.set_items(self.deck)
            self.save_deck()
            self.bar.note("Deck cleared")

    def save_decks(self):
        DECKS_FILE.parent.mkdir(parents=True, exist_ok=True)
        DECKS_FILE.write_text(json.dumps({"current": self.current, "decks": self.decks}, indent=1), encoding="utf-8")

    def update_total(self):
        cards = sum(e["qty"] for e in self.deck)
        total, unpriced = 0.0, 0
        for e in self.deck:
            prices = e["card"].get("prices") or {}
            price = next((prices[k] for k in ("usd", "usd_foil", "usd_etched") if prices.get(k)), None)
            if price is None:
                unpriced += e["qty"]
            else:
                total += float(price) * e["qty"]
        if not cards:                       # nothing to total: say what to do, and no Clear button
            self.deck_total.configure(text="Empty deck", text_color=C["muted"])
            self.deck_note.configure(text="Paste a list with Ctrl+Shift+V")
            self.deck_clear.grid_remove()
            return
        self.deck_total.configure(text=f"{cards} card{'' if cards == 1 else 's'} ({len(self.deck)} unique)", text_color=C["text"])
        self.deck_note.configure(text=f"≈ ${total:,.2f}  ·  " + (f"{unpriced} without a price" if unpriced else "Scryfall estimates"))
        self.deck_clear.grid()

    def save_deck(self):
        self.update_total()
        self.save_decks()
        self.deck_list.refresh()
        if self.deck_view:
            self.show_deck()
        if self.selected:
            self.render_detail()

    def entry_for(self, card: dict) -> dict | None:
        return next((e for e in self.deck if e["card"]["id"] == card["id"]), None)

    def copies_in_deck(self, card: dict) -> int:
        e = self.entry_for(card)
        return e["qty"] if e else 0

    def add_card(self, card: dict, n: int = 1):
        e = self.entry_for(card)
        if e:
            e["qty"] = min(99, e["qty"] + n)
        else:
            self.deck.append({"card": {k: card[k] for k in KEEP if k in card}, "qty": n})
            self.deck.sort(key=lambda x: (not x.get("commander"), x["card"]["name"].lower()))
            self.deck_list.set_items(self.deck)
        self.save_deck()
        self.bar.note(f"Added {card['name']}  ·  deck: {sum(x['qty'] for x in self.deck)} cards")

    def set_qty(self, entry: dict, qty: int):
        if qty <= 0:
            self.remove_entry(entry)
            return
        entry["qty"] = min(99, qty)
        self.save_deck()

    def remove_entry(self, entry: dict):
        self.deck.remove(entry)
        self.save_deck()
        self.bar.note(f"Removed {entry['card']['name']}  ·  deck: {sum(x['qty'] for x in self.deck)} cards")

    def deck_menu(self, entry: dict):
        def ask_qty():
            v = ui.prompt(self, "Copies", "How many copies?", value=str(entry["qty"]), ok="Set")
            if v and v.strip().isdigit():
                self.set_qty(entry, int(v))
        return [("One more", lambda: self.set_qty(entry, entry["qty"] + 1)),
                ("One fewer", lambda: self.set_qty(entry, entry["qty"] - 1)),
                ("Set copies…", ask_qty)]

    # ------------------------------------------------- deck from the clipboard
    def paste_deck(self):
        """Read a deck list (Commander / Deck sections, '1 Sol Ring (SOC) 128') from the clipboard and load it."""
        try:
            text = self.clipboard_get()
        except tk.TclError:
            text = ""
        wants = decklist.parse(text)
        if not wants:
            self.bar.note("The clipboard has no deck list. Copy one from MOXGATE or Moxfield first.", "error", ms=6000)
            return
        mode = "replace"
        if self.deck:
            pick = ui.dialog(self, "Load deck", f"The clipboard has {sum(w.qty for w in wants)} cards. "
                             f"“{self.current}” already has {sum(e['qty'] for e in self.deck)} cards. Replace it, add to it, or keep it and start a new deck?",
                             ("Cancel", "Add to this deck", "Replace this deck", "New deck"))
            if pick is None or pick == "Cancel":
                return
            mode = {"Add to this deck": "add", "Replace this deck": "replace", "New deck": "new"}[pick]
        self.bar.note(f"Looking up {len(wants)} cards…", ms=0)

        def work():
            try:
                found, missing = decklist.resolve(wants, api_post)
                self.events.put(("deck", None, mode, found, missing, ""))
            except (OSError, ValueError, urllib.error.URLError) as e:
                self.events.put(("deck", None, mode, [], [], f"Can't reach Scryfall ({e})"))
        self.fast_pool.submit(work)

    def on_deck_loaded(self, mode: str, found: list, missing: list, error: str):
        if error or not found:
            self.bar.note(error or "None of those cards were found on Scryfall.", "error", ms=8000)
            return
        if mode == "new":
            if not self.new_deck(self.unique_name(next((w.name for w, _c in found if w.commander), "Imported deck"))):
                return
        elif mode == "replace":
            self.deck.clear()
        for want, card in found:
            e = self.entry_for(card)
            if e:
                e["qty"] = min(99, e["qty"] + want.qty)
                e["commander"] = e.get("commander") or want.commander
            else:
                entry = {"card": {k: card[k] for k in KEEP if k in card}, "qty": min(99, want.qty)}
                if want.commander:
                    entry["commander"] = True
                self.deck.append(entry)
        self.deck.sort(key=lambda x: (not x.get("commander"), x["card"]["name"].lower()))
        self.deck_list.set_items(self.deck)
        self.save_deck()
        total = sum(e["qty"] for e in self.deck)
        if missing:
            names = ", ".join(w.name for w in missing[:3]) + ("…" if len(missing) > 3 else "")
            self.bar.note(f"Not found: {names}", "error", ms=10000)
        else:
            self.bar.note(f"Loaded {total} cards", ms=6000)
        if self.deck and not self.selected:
            self.select(self.deck[0]["card"], reveal=False)

    # ------------------------------------------------------------ print sheets
    def open_print(self):
        ui.toggle_window(self, "print", self.build_print)

    def build_print(self):
        if not self.deck:
            self.bar.note("The deck is empty: double-click cards to add them", "error")
            return None
        items = []
        for e in self.deck:
            card = e["card"]
            items.append(PrintItem(card["name"], card["id"], e["qty"],
                                   [lambda f=f: cached_image(f) for f in faces(card)]))
        return PrintWindow(self, items, SheetSettings.from_dict(self.settings.get("print", {})), self.make_pdf)

    def make_pdf(self, items: list, sheet: SheetSettings):
        from tkinter import filedialog
        self.settings["print"] = sheet.to_dict()
        path = filedialog.asksaveasfilename(parent=self, title="Save print sheets", defaultextension=".pdf",
                                            initialdir=str(Path.home() / "Documents") if (Path.home() / "Documents").is_dir() else str(Path.home()),
                                            initialfile=f"{self.current}-sheets.pdf".replace("/", "-"), filetypes=[("PDF", "*.pdf")])
        if not path:
            return
        cards = {e["card"]["id"]: e["card"] for e in self.deck}
        jobs = [(cards[it.key], it.copies) for it in items if it.key in cards]
        layout = SheetLayout(sheet)

        def work():
            try:
                urls = {}
                for card, _n in jobs:
                    for f in faces(card):
                        urls[(card["id"], id(f))] = print_url(f, sheet.small_file)
                unique = sorted({u for u in urls.values() if u})
                got, done = {}, 0
                for u in unique:
                    done += 1
                    self.events.put(("note", None, f"Fetching images {done} of {len(unique)}…", "muted", 0))
                    got[u] = fetch_image(u)
                images = []
                for card, n in jobs:
                    for _ in range(n):
                        for f in faces(card):
                            p = got.get(urls[(card["id"], id(f))])
                            if p:
                                images.append(str(p))
                if not images:
                    raise OSError("No card images could be downloaded.")
                write_pdf(path, layout, images, "Card sheets",
                          "Proxy sheets for personal play  ·  card images from Scryfall  ·  Magic: The Gathering is © Wizards of the Coast")
                self.events.put(("pdf", None, path, len(images), layout.sheets_for(len(images)), ""))
            except (PdfUnavailable, OSError, ValueError, urllib.error.URLError) as e:
                self.events.put(("pdf", None, path, 0, 0, str(e)))
        self.bar.note("Fetching images…", ms=0)
        self.fast_pool.submit(work)

    def on_pdf(self, path: str, cards: int, sheets: int, error: str):
        if error:
            self.bar.note(error.splitlines()[0][:100], "error", ms=8000)
            return
        self.bar.note(f"Saved {Path(path).name}: {cards} cards on {sheets} sheet{'' if sheets == 1 else 's'}", ms=8000)

    def toggle_details(self):
        hide = bool(self.detail.winfo_ismapped())
        if hide:
            self.detail.grid_remove()
        else:
            self.detail.grid()
        self.settings["details_hidden"] = hide
        self.relayout_later()

    def zoom(self, step):
        size = ui.FONT_SIZE if step == 0 else min(ui.FONT_MAX, max(ui.FONT_MIN, self.font_size + step))
        limit = " (largest)" if size == ui.FONT_MAX else " (smallest)" if size == ui.FONT_MIN else ""
        self.bar.note(f"Text size {size}{limit}  ·  Ctrl+0 resets to {ui.FONT_SIZE}")
        if size != self.font_size:
            self.font_size = size
            self.settings["font_size"] = size
            self.render_detail()
            if self.cards:
                self.build_grid()

    def close(self):
        self.settings["geometry"] = self.geometry()
        self.pool.shutdown(wait=False, cancel_futures=True)
        self.fast_pool.shutdown(wait=False, cancel_futures=True)
        self.destroy()


def selftest() -> int:
    """`--selftest`: check the build is complete (icons, CTk theme files). No display needed."""
    import customtkinter
    problems = []
    for name in ("panel-left", "sun", "moon"):
        if not (ui.ICON_DIR / f"{name}.png").exists():
            problems.append(f"missing icon: {name}")
    if not (ui.HERE / "icon.png").exists():
        problems.append("missing icon.png")
    if not (Path(customtkinter.__file__).parent / "assets" / "themes" / "blue.json").exists():
        problems.append("customtkinter theme files missing (build needs --collect-all customtkinter)")
    print(f"{APP_TITLE} {APP_VERSION} selftest: " + ("OK" if not problems else "FAILED"))
    for line in problems:
        print("  -", line)
    return 1 if problems else 0


if __name__ == "__main__":
    import sys
    if "--version" in sys.argv:
        print(f"{APP_TITLE} {APP_VERSION}")
        sys.exit(0)
    if "--selftest" in sys.argv:
        sys.exit(selftest())
    settings = ui.Settings(APP_NAME)
    ui.setup(settings.get("theme", "dark"))
    App().mainloop()
