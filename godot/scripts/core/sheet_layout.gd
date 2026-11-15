class_name SheetLayout
extends RefCounted
## Print sheets: where the cards go on a page. Pure arithmetic in millimetres, no UI, so the preview and
## the PDF can never disagree. Origin is the top-left of the page.

const CARD_W := 63.5        # a standard Magic card, exactly 2.5 x 3.5 in
const CARD_H := 88.9
const PAPERS := [["Letter", 215.9, 279.4], ["Legal", 215.9, 355.6], ["A4", 210.0, 297.0], ["A3", 297.0, 420.0],
	["Tabloid (11 x 17 in)", 279.4, 431.8], ["12 x 18 in", 304.8, 457.2]]
const EPS := 0.01
const DEFAULTS := {"paper": "Letter", "landscape": true, "inches": true, "margin_mm": 6.35, "gutter_mm": 2.54,
	"crop_marks": true, "small_file": false}

var page_w: float
var page_h: float
var card_w := CARD_W
var card_h := CARD_H
var margin: float
var gutter: float
var crop: bool
var cols: int
var rows: int
var origin_x: float
var origin_y: float
var mark_left := 0.0
var mark_right := 0.0
var mark_top := 0.0
var mark_bottom := 0.0


## Settings dict with every key of DEFAULTS, the wrong types replaced by the default.
static func settings_from(d: Variant) -> Dictionary:
	var s := DEFAULTS.duplicate()
	if d is Dictionary:
		for k in s:
			if d.has(k) and typeof(d[k]) == typeof(s[k]):
				s[k] = d[k]
			elif d.has(k) and s[k] is float and (d[k] is int or d[k] is float):
				s[k] = float(d[k])
	return s


func _init(s: Dictionary) -> void:
	var paper: Array = PAPERS[0]
	for p in PAPERS:
		if p[0] == s["paper"]:
			paper = p
	page_w = paper[2] if s["landscape"] else paper[1]
	page_h = paper[1] if s["landscape"] else paper[2]
	margin = maxf(0.0, s["margin_mm"])
	gutter = maxf(0.0, s["gutter_mm"])
	crop = s["crop_marks"]
	cols = maxi(0, int(floor((page_w - 2 * margin + gutter + EPS) / (card_w + gutter))))
	rows = maxi(0, int(floor((page_h - 2 * margin + gutter + EPS) / (card_h + gutter))))
	origin_x = (page_w - grid_w()) / 2
	origin_y = (page_h - grid_h()) / 2
	if fits() and crop:
		mark_left = _mark(origin_x - margin)
		mark_right = _mark(page_w - (origin_x + grid_w()) - margin)
		mark_top = _mark(origin_y - margin)
		mark_bottom = _mark(page_h - (origin_y + grid_h()) - margin)


## A tick starts 1 mm off the card and is up to 3 mm long, but must stay inside the printable area.
static func _mark(room: float) -> float:
	return minf(3.0, room - 1) if room >= 2 else 0.0


func per_sheet() -> int:
	return cols * rows


func fits() -> bool:
	return per_sheet() > 0


func grid_w() -> float:
	return cols * card_w + maxi(0, cols - 1) * gutter


func grid_h() -> float:
	return rows * card_h + maxi(0, rows - 1) * gutter


func all_marks_fit() -> bool:
	return minf(minf(mark_left, mark_right), minf(mark_top, mark_bottom)) > 0


func missing_sides() -> Array:
	var out := []
	for pair in [["left", mark_left], ["right", mark_right], ["top", mark_top], ["bottom", mark_bottom]]:
		if pair[1] <= 0:
			out.append(pair[0])
	return out


func sheets_for(cards: int) -> int:
	return 0 if not fits() else ceili(float(cards) / per_sheet())


## Top-left corner (mm) of slot i, left to right then down.
func slot(i: int) -> Vector2:
	@warning_ignore("integer_division")
	return Vector2(origin_x + (i % cols) * (card_w + gutter), origin_y + (i / cols) * (card_h + gutter))


## Crop-mark segments [Vector2 a, Vector2 b] in mm: ticks in the margins, in line with every card edge.
func marks() -> Array:
	var out := []
	if not fits() or not crop:
		return out
	var xs := {}
	var ys := {}
	for c in cols:
		var x := origin_x + c * (card_w + gutter)
		xs[x] = true
		xs[x + card_w] = true
	for r in rows:
		var y := origin_y + r * (card_h + gutter)
		ys[y] = true
		ys[y + card_h] = true
	var gap := 1.0
	for x in xs:
		if mark_top > 0:
			out.append([Vector2(x, origin_y - gap), Vector2(x, origin_y - gap - mark_top)])
		if mark_bottom > 0:
			out.append([Vector2(x, origin_y + grid_h() + gap), Vector2(x, origin_y + grid_h() + gap + mark_bottom)])
	for y in ys:
		if mark_left > 0:
			out.append([Vector2(origin_x - gap, y), Vector2(origin_x - gap - mark_left, y)])
		if mark_right > 0:
			out.append([Vector2(origin_x + grid_w() + gap, y), Vector2(origin_x + grid_w() + gap + mark_right, y)])
	return out
