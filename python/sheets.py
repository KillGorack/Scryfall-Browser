"""Print sheets: where the cards go on a page, and the PDF. Pure arithmetic, no UI, so the preview and the
PDF can never disagree. A port of TCG-Creator's SheetLayout / SheetPdf (same rules, same defaults).

Needs reportlab only for write_pdf (Fedora: sudo dnf install python3-reportlab)."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Iterator

CARD_W, CARD_H = 63.5, 88.9         # mm: a standard Magic card, exactly 2.5 x 3.5 in

PAPERS = [("Letter", 215.9, 279.4), ("Legal", 215.9, 355.6), ("A4", 210.0, 297.0), ("A3", 297.0, 420.0),
          ("Tabloid (11 x 17 in)", 279.4, 431.8), ("12 x 18 in", 304.8, 457.2)]

EPS = 0.01


@dataclass
class SheetSettings:
    paper: str = "Letter"
    landscape: bool = True
    inches: bool = True
    margin_mm: float = 6.35         # 0.25 in: the edge a home printer cannot reach
    gutter_mm: float = 2.54         # 0.1 in between cards (0 = neighbours share a cut line)
    crop_marks: bool = True
    small_file: bool = False        # use the JPEG-size image (about 1/10 of the PDF size) instead of the 300 dpi PNG

    @classmethod
    def from_dict(cls, d: dict) -> "SheetSettings":
        s = cls()
        for k in s.__dict__:
            if k in d and isinstance(d[k], type(getattr(s, k))):
                setattr(s, k, d[k])
        return s

    def to_dict(self) -> dict:
        return dict(self.__dict__)


def _mark(room: float) -> float:
    """A tick starts 1 mm off the card and is up to 3 mm long, but must stay inside the printable area."""
    return min(3.0, room - 1) if room >= 2 else 0.0


class SheetLayout:
    def __init__(self, s: SheetSettings, card_w: float = CARD_W, card_h: float = CARD_H):
        name, w, h = next((p for p in PAPERS if p[0] == s.paper), PAPERS[0])
        self.page_w, self.page_h = (h, w) if s.landscape else (w, h)
        self.card_w, self.card_h = card_w, card_h
        self.margin, self.gutter = max(0.0, s.margin_mm), max(0.0, s.gutter_mm)
        self.crop = s.crop_marks
        usable_w, usable_h = self.page_w - 2 * self.margin, self.page_h - 2 * self.margin
        self.cols = max(0, int((usable_w + self.gutter + EPS) // (card_w + self.gutter)))
        self.rows = max(0, int((usable_h + self.gutter + EPS) // (card_h + self.gutter)))
        self.origin_x = (self.page_w - self.grid_w) / 2          # the grid is centered on the page
        self.origin_y = (self.page_h - self.grid_h) / 2
        self.mark_left = self.mark_right = self.mark_top = self.mark_bottom = 0.0
        if self.fits and self.crop:
            self.mark_left = _mark(self.origin_x - self.margin)
            self.mark_right = _mark(self.page_w - (self.origin_x + self.grid_w) - self.margin)
            self.mark_top = _mark(self.origin_y - self.margin)
            self.mark_bottom = _mark(self.page_h - (self.origin_y + self.grid_h) - self.margin)

    @property
    def per_sheet(self) -> int:
        return self.cols * self.rows

    @property
    def fits(self) -> bool:
        return self.per_sheet > 0

    @property
    def grid_w(self) -> float:
        return self.cols * self.card_w + max(0, self.cols - 1) * self.gutter

    @property
    def grid_h(self) -> float:
        return self.rows * self.card_h + max(0, self.rows - 1) * self.gutter

    @property
    def all_marks_fit(self) -> bool:
        return min(self.mark_left, self.mark_right, self.mark_top, self.mark_bottom) > 0

    def missing_sides(self) -> list[str]:
        return [n for n, v in (("left", self.mark_left), ("right", self.mark_right),
                               ("top", self.mark_top), ("bottom", self.mark_bottom)) if v <= 0]

    def sheets_for(self, cards: int) -> int:
        return 0 if not self.fits else -(-cards // self.per_sheet)

    def slot(self, i: int) -> tuple[float, float]:
        """Top-left corner (mm, from the top-left of the page) of slot i, left to right then down."""
        c, r = i % self.cols, i // self.cols
        return self.origin_x + c * (self.card_w + self.gutter), self.origin_y + r * (self.card_h + self.gutter)

    def marks(self) -> Iterator[tuple[float, float, float, float]]:
        """Crop-mark segments (x1, y1, x2, y2) in mm: ticks in the margins, in line with every card edge."""
        if not self.fits or not self.crop:
            return
        xs = sorted({v for c in range(self.cols) for v in (self.origin_x + c * (self.card_w + self.gutter),
                                                          self.origin_x + c * (self.card_w + self.gutter) + self.card_w)})
        ys = sorted({v for r in range(self.rows) for v in (self.origin_y + r * (self.card_h + self.gutter),
                                                          self.origin_y + r * (self.card_h + self.gutter) + self.card_h)})
        gap = 1.0
        for x in xs:
            if self.mark_top > 0:
                yield x, self.origin_y - gap, x, self.origin_y - gap - self.mark_top
            if self.mark_bottom > 0:
                yield x, self.origin_y + self.grid_h + gap, x, self.origin_y + self.grid_h + gap + self.mark_bottom
        for y in ys:
            if self.mark_left > 0:
                yield self.origin_x - gap, y, self.origin_x - gap - self.mark_left, y
            if self.mark_right > 0:
                yield self.origin_x + self.grid_w + gap, y, self.origin_x + self.grid_w + gap + self.mark_right, y


class PdfUnavailable(Exception):
    pass


def write_pdf(path, layout: SheetLayout, images: list[str], title: str = "Card sheets", note: str = "") -> None:
    """One page per `per_sheet` entries of `images` (file paths, already repeated for copies), at true size.
    The card images are placed whole and uniformly scaled (never cropped, stretched or marked). `note` is a
    small line in the page margin, outside the cards."""
    try:
        from reportlab.lib.units import mm
        from reportlab.pdfgen import canvas
    except ImportError as e:
        raise PdfUnavailable("PDF export needs the reportlab package.\n\nInstall it with:\n"
                             "sudo dnf install python3-reportlab") from e
    if not layout.fits:
        raise ValueError("The cards do not fit on this paper.")
    c = canvas.Canvas(str(path), pagesize=(layout.page_w * mm, layout.page_h * mm))
    c.setTitle(title)
    c.setCreator("Scryfall Browser")
    pages = layout.sheets_for(len(images))
    for page in range(pages):
        for i, img in enumerate(images[page * layout.per_sheet:(page + 1) * layout.per_sheet]):
            x, y = layout.slot(i)
            c.drawImage(img, x * mm, (layout.page_h - y - layout.card_h) * mm, layout.card_w * mm, layout.card_h * mm,
                        mask="auto")
        c.setLineWidth(0.3)
        c.setStrokeColorRGB(0, 0, 0)
        for x1, y1, x2, y2 in layout.marks():
            c.line(x1 * mm, (layout.page_h - y1) * mm, x2 * mm, (layout.page_h - y2) * mm)
        if note and layout.margin >= 3:
            c.setFont("Helvetica", 5.5)
            c.setFillColorRGB(0.45, 0.45, 0.45)
            c.drawCentredString(layout.page_w / 2 * mm, 1.6 * mm, f"{note}  ·  sheet {page + 1} of {pages}")
        c.showPage()
    c.save()
