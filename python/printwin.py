"""Print sheets window: pick cards and copies, choose paper and layout, see the sheets, make the PDF.
Same screen as TCG-Creator's Print sheets (cards | paper | layout on the left, sheet preview on the right,
summary and Make PDF along the bottom), built from Dave-Standard parts."""
from __future__ import annotations

import tkinter as tk
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

import dave_theme as ui
import customtkinter as ctk
from PIL import Image, ImageTk
from dave_theme import C, GUTTER

from sheets import PAPERS, SheetLayout, SheetSettings

IN = 25.4


@dataclass
class PrintItem:
    """One row in the Cards list. `faces` has one entry per printed card per copy (two for a double-faced card):
    each is a callable giving the preview image file (or None if it is not on disk yet)."""
    title: str
    key: str
    copies: int
    faces: list[Callable[[], Path | None]] = field(default_factory=list)
    selected: bool = True


class PrintWindow(ctk.CTkToplevel):
    def __init__(self, master, items: list[PrintItem], settings: SheetSettings,
                 on_make: Callable[[list[PrintItem], SheetSettings], None]):
        super().__init__(master, fg_color=C["window"])
        self.title("Print sheets")
        self.geometry("1080x740")
        self.minsize(940, 620)
        self.transient(master)
        self.items, self.s, self.on_make = items, settings, on_make
        self.sheet = 0
        self._loading = True
        self._rows: list[tuple[PrintItem, ctk.CTkCheckBox, ctk.CTkEntry]] = []
        self._photos: list[ImageTk.PhotoImage] = []
        self._resized: dict = {}
        self._job = None

        self.grid_columnconfigure(0, minsize=400 + GUTTER)
        self.grid_columnconfigure(1, weight=1)
        self.grid_rowconfigure(0, weight=1)

        # ---- left column: Cards | Paper | Layout (scrolls, so the wheel works on a short window)
        left = ui.scroll_frame(self, bar_width=GUTTER, track="window")
        left.grid(row=0, column=0, sticky="nsew")
        self._cards_section(left).grid(row=0, column=0, sticky="ew", padx=(GUTTER, GUTTER), pady=(GUTTER, 0))
        self._paper_section(left).grid(row=1, column=0, sticky="ew", padx=(GUTTER, GUTTER), pady=(GUTTER, 0))
        self._layout_section(left).grid(row=2, column=0, sticky="ew", padx=(GUTTER, GUTTER), pady=(GUTTER, GUTTER))

        # ---- right: preview
        prev = ui.section(self, "Preview")
        prev.grid(row=0, column=1, sticky="nsew", padx=(0, GUTTER), pady=(GUTTER, 0))
        nav = ctk.CTkFrame(prev.body, fg_color="transparent")
        nav.pack(side="bottom", pady=(8, 0))
        self.prev_btn = ui.icon_button(nav, "chevron-left", lambda: self.step_sheet(-1), "Previous sheet")
        self.prev_btn.pack(side="left")
        self.sheet_text = ui.label(nav, "", width=130)
        self.sheet_text.configure(anchor="center")
        self.sheet_text.pack(side="left", padx=10)
        self.next_btn = ui.icon_button(nav, "chevron-right", lambda: self.step_sheet(1), "Next sheet")
        self.next_btn.pack(side="left")
        self.canvas = tk.Canvas(prev.body, highlightthickness=0, bd=0, bg=ui.cur("hover"))
        self.canvas.pack(fill="both", expand=True)
        self.canvas.bind("<Configure>", lambda _e: self.draw_later())
        ui.on_theme_change(self._recolor)

        # ---- bottom bar: summary | Cancel, Make PDF
        bar = ui.Panel(self)
        bar.grid(row=1, column=0, columnspan=2, sticky="ew", padx=GUTTER, pady=GUTTER)
        bar.grid_columnconfigure(0, weight=1)
        self.summary = ui.label(bar, "")
        self.summary.grid(row=0, column=0, sticky="w", padx=14, pady=8)
        ui.button(bar, "Cancel", self.destroy).grid(row=0, column=1, padx=(0, 6), pady=8)
        self.make_btn = ui.button(bar, "Make PDF", self.make, width=90)
        self.make_btn.grid(row=0, column=2, padx=(0, 10), pady=8)

        self.bind("<Escape>", lambda _e: self.destroy())
        self._loading = False
        self.refresh()
        self.after(150, self.focus)

    # --------------------------------------------------------------- sections
    def _cards_section(self, master):
        p = ui.section(master, "Cards")
        for i, (text, fn) in enumerate((("None", lambda: self.select_all(False)), ("All", lambda: self.select_all(True)))):
            ui.link(p, text, fn).place(relx=1.0, x=-14 - 38 * i, y=10, anchor="ne")
        box = ui.scroll_frame(p.body, height=230, bar_width=8, track="surface")
        box.pack(fill="x")
        box.grid_columnconfigure(0, weight=1)
        for r, item in enumerate(self.items):
            cb = ui.checkbox(box, item.title, item.selected, command=lambda it=item: self._toggle(it))
            cb.grid(row=r, column=0, sticky="w", pady=(0, 3))
            en = ui.entry(box, width=56, justify="center")
            en.insert(0, str(item.copies))
            en.grid(row=r, column=1, padx=(8, 8), pady=(0, 3))
            ui.Tooltip(en, "Copies to print")
            en.bind("<KeyRelease>", lambda _e, it=item, e=en: self._copies(it, e))
            self._rows.append((item, cb, en))
        if not self.items:
            ui.label(box, "The deck is empty. Add cards with Add to deck.", muted=True).grid(row=0, column=0, sticky="w")
        return p

    def _paper_section(self, master):
        p = ui.section(master, "Paper")
        f0, self.paper_box, _ = ui.field(p.body, "Paper size", lambda f: ui.quiet_select(
            f, [n for n, _, _ in PAPERS], lambda _v: self.refresh(), width=360), reserve=False)
        f0.pack(fill="x")
        self.paper_box.pack_configure(fill="x")
        row = ctk.CTkFrame(p.body, fg_color="transparent")
        row.pack(fill="x", pady=(8, 0))
        row.grid_columnconfigure((0, 1), weight=1, uniform="a")
        f1, self.orient_box, _ = ui.field(row, "Orientation", lambda f: ui.quiet_select(
            f, ["Portrait", "Landscape"], lambda _v: self.refresh(), width=170), reserve=False)
        f1.grid(row=0, column=0, sticky="ew", padx=(0, 5))
        f2, self.units_box, _ = ui.field(row, "Units", lambda f: ui.quiet_select(
            f, ["Inches", "Millimetres"], lambda _v: self.change_units(), width=170), reserve=False)
        f2.grid(row=0, column=1, sticky="ew", padx=(5, 0))
        for box in (self.orient_box, self.units_box):
            box.pack_configure(fill="x")
        self.paper_box.set(self.s.paper)
        self.orient_box.set("Landscape" if self.s.landscape else "Portrait")
        self.units_box.set("Inches" if self.s.inches else "Millimetres")
        return p

    def _layout_section(self, master):
        p = ui.section(master, "Layout")
        row = ctk.CTkFrame(p.body, fg_color="transparent")
        row.pack(fill="x")
        row.grid_columnconfigure((0, 1), weight=1, uniform="a")
        f1, self.margin_box, _ = ui.field(row, "Printer margin", lambda f: ui.entry(f), reserve=False)
        f1.grid(row=0, column=0, sticky="ew", padx=(0, 5))
        f2, self.gutter_box, _ = ui.field(row, "Gap between cards", lambda f: ui.entry(f), reserve=False)
        f2.grid(row=0, column=1, sticky="ew", padx=(5, 0))
        self._unit_labels = [(f1.winfo_children()[0].winfo_children()[0], "Printer margin"),
                             (f2.winfo_children()[0].winfo_children()[0], "Gap between cards")]
        ui.Tooltip(self.margin_box, "The edge of the paper your printer cannot print on. "
                                    "Most home printers need about 0.25 in (6 mm).")
        ui.Tooltip(self.gutter_box, "0 means neighbouring cards share one cut line.")
        for box in (self.margin_box, self.gutter_box):
            box.bind("<KeyRelease>", lambda _e: self.refresh())
            box.bind("<FocusOut>", lambda _e: self.show_units())
            box.bind("<Up>", lambda e, b=box: self.nudge(b, 1))
            box.bind("<Down>", lambda e, b=box: self.nudge(b, -1))
        self.show_units()
        self.marks_cb = ui.checkbox(p.body, "Crop marks in the margins", self.s.crop_marks, command=self.refresh)
        self.marks_cb.pack(anchor="w", pady=(10, 0))
        self.small_cb = ui.checkbox(p.body, "Smaller file (lower image quality)", self.s.small_file, command=self.refresh)
        self.small_cb.pack(anchor="w", pady=(8, 0))
        ui.Tooltip(self.small_cb, "Uses the JPEG-size card images: about a tenth of the file size, and still fine for home play.")
        self.layout_text = ui.label(p.body, "", bold=True)
        self.layout_text.pack(anchor="w", pady=(10, 0))
        self.warn_text = ui.label(p.body, "", muted=True, wraplength=350, size=ui.FONT_SIZE - 1)
        self.warn_text.pack(anchor="w", pady=(4, 0))
        ui.label(p.body, "Print the PDF at 100% (Actual size). Do not choose Fit to page: that shrinks the cards.",
                 muted=True, wraplength=350, size=ui.FONT_SIZE - 1).pack(anchor="w", pady=(6, 0))
        return p

    # ------------------------------------------------------- units and numbers
    @property
    def factor(self) -> float:
        return IN if self.s.inches else 1.0

    def fmt(self, mm: float) -> str:
        v = round(mm / self.factor, 3)
        return f"{v:.3f}".rstrip("0").rstrip(".") if self.s.inches else f"{v:.1f}".rstrip("0").rstrip(".")

    def show_units(self):
        """Show the stored (mm) margin and gap in the chosen units. Boxes being typed in are left alone."""
        for box, mm in ((self.margin_box, self.s.margin_mm), (self.gutter_box, self.s.gutter_mm)):
            if self.focus_get() is not box or not self.number(box.get())[0]:
                box.delete(0, "end")
                box.insert(0, self.fmt(mm) or "0")
        unit = "in" if self.s.inches else "mm"
        for lab, name in self._unit_labels:
            lab.configure(text=f"{name} ({unit})")

    @staticmethod
    def number(text: str) -> tuple[bool, float]:
        try:
            v = float(text.strip().replace(",", "."))
            return (v >= 0), max(0.0, v)
        except ValueError:
            return False, 0.0

    def nudge(self, box, direction: int):
        ok, v = self.number(box.get())
        v = max(0.0, (v if ok else 0.0) + direction * (0.05 if self.s.inches else 1))
        box.delete(0, "end")
        box.insert(0, f"{round(v, 3):g}")
        self.refresh()
        return "break"

    def change_units(self):
        if self._loading:
            return
        self.s.inches = self.units_box.get() == "Inches"
        self.show_units()
        self.refresh()

    # ----------------------------------------------------------------- cards
    def _toggle(self, item: PrintItem):
        for it, cb, en in self._rows:
            if it is item:
                it.selected = bool(cb.get())
                en.configure(state="normal" if it.selected else "disabled")
        self.refresh()

    def _copies(self, item: PrintItem, entry):
        digits = "".join(ch for ch in entry.get() if ch.isdigit())[:2]
        item.copies = int(digits) if digits else 0
        self.refresh()

    def select_all(self, on: bool):
        for it, cb, en in self._rows:
            it.selected = on
            cb.select() if on else cb.deselect()
            en.configure(state="normal" if on else "disabled")
        self.refresh()

    def flat(self) -> list[Callable[[], Path | None]]:
        return [f for it in self.items if it.selected for _ in range(it.copies) for f in it.faces]

    # ---------------------------------------------------- recompute and redraw
    def read_settings(self):
        self.s.paper = self.paper_box.get()
        self.s.landscape = self.orient_box.get() == "Landscape"
        self.s.crop_marks = bool(self.marks_cb.get())
        self.s.small_file = bool(self.small_cb.get())
        ok, v = self.number(self.margin_box.get())
        if ok:
            self.s.margin_mm = v * self.factor     # text that is not a number keeps the last good value
        ok, v = self.number(self.gutter_box.get())
        if ok:
            self.s.gutter_mm = v * self.factor

    def refresh(self):
        if self._loading:
            return
        self.read_settings()
        lay = self.lay = SheetLayout(self.s)
        total = len(self.flat())
        sheets = lay.sheets_for(total)
        self.sheet = max(0, min(self.sheet, sheets - 1))
        self.layout_text.configure(text=f"{lay.cols} across × {lay.rows} down = {lay.per_sheet} cards per sheet" if lay.fits else "")
        if not lay.fits:
            msg, tone = "The cards do not fit on this paper with these margins. Try a smaller margin or gap, or another paper size.", "error"
        elif self.s.crop_marks and not lay.all_marks_fit:
            msg, tone = ("There is not enough room for crop marks on the " + ", ".join(lay.missing_sides())
                         + ". Use a smaller margin or gap, or turn crop marks off."), "error"
        else:
            msg, tone = "", "muted"
        self.warn_text.configure(text=msg, text_color=C[tone])
        self.summary.configure(text="" if not lay.fits else "Choose at least one card." if total == 0
                               else f"{total} card{'' if total == 1 else 's'} on {sheets} sheet{'' if sheets == 1 else 's'}")
        self.sheet_text.configure(text=f"Sheet {self.sheet + 1} of {sheets}" if sheets else "")
        self.prev_btn.configure(state="normal" if self.sheet > 0 else "disabled")
        self.next_btn.configure(state="normal" if self.sheet < sheets - 1 else "disabled")
        self.make_btn.configure(state="normal" if lay.fits and total else "disabled")
        self.draw_later()

    def step_sheet(self, d: int):
        self.sheet += d
        self.refresh()

    def _recolor(self):
        try:
            self.canvas.configure(bg=ui.cur("hover"))
            self.draw()
        except tk.TclError:
            pass

    def draw_later(self):
        if self._job:
            self.after_cancel(self._job)
        self._job = self.after(60, self.draw)

    def draw(self):
        self._job = None
        cv, lay = self.canvas, getattr(self, "lay", None)
        if lay is None:
            return
        cv.delete("all")
        self._photos = []
        cw, ch = cv.winfo_width(), cv.winfo_height()
        if cw < 50 or ch < 50:
            return
        k = min((cw - 20) / lay.page_w, (ch - 20) / lay.page_h)          # pixels per mm
        ox, oy = (cw - lay.page_w * k) / 2, (ch - lay.page_h * k) / 2

        def px(x, y):
            return ox + x * k, oy + y * k

        cv.create_rectangle(*px(0, 0), *px(lay.page_w, lay.page_h), fill="#ffffff", outline="#8a8a8a")
        if not lay.fits:
            return
        cv.create_rectangle(*px(lay.margin, lay.margin), *px(lay.page_w - lay.margin, lay.page_h - lay.margin),
                            outline="#b8b8c8", dash=(4, 4))                  # what the printer can reach
        flat = self.flat()
        for slot in range(lay.per_sheet):
            x, y = lay.slot(slot)
            x0, y0, x1, y1 = *px(x, y), *px(x + lay.card_w, y + lay.card_h)
            idx = self.sheet * lay.per_sheet + slot
            if idx >= len(flat):
                cv.create_rectangle(x0, y0, x1, y1, outline="#d0d0d8", dash=(3, 3))
                continue
            path = flat[idx]()
            photo = self._thumb(path, round(x1 - x0), round(y1 - y0)) if path else None
            if photo:
                self._photos.append(photo)
                cv.create_image(x0, y0, image=photo, anchor="nw")
            else:
                cv.create_rectangle(x0, y0, x1, y1, fill="#cccccc", outline="#555555")
        for x1, y1, x2, y2 in lay.marks():
            cv.create_line(*px(x1, y1), *px(x2, y2), fill="#000000")

    def _thumb(self, path: Path, w: int, h: int):
        key = (str(path), w, h)
        if key not in self._resized:
            try:
                with Image.open(path) as im:
                    self._resized[key] = im.convert("RGBA").resize((max(1, w), max(1, h)), Image.LANCZOS)
            except OSError:
                return None
        return ImageTk.PhotoImage(self._resized[key])

    # -------------------------------------------------------------------- go
    def make(self):
        self.refresh()
        if not (self.lay.fits and self.flat()):
            return
        self.on_make([it for it in self.items if it.selected and it.copies], self.s)
        self.destroy()
