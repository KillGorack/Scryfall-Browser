class_name ManaCost
extends Control
## A mana cost as Scryfall's real symbols: "{2}{W}{U/B}" -> three symbol images (see Mana).
## Until a symbol's image has loaded, a plain coloured pip stands in for it.

const COLORS := {
	"W": Color("#f6f0c6"), "U": Color("#4fa8ff"), "B": Color("#a58bc2"), "R": Color("#ff5a3d"),
	"G": Color("#2fd27a"), "C": Color("#c9c2d6"), "S": Color("#cfe9ff"),
}
const GENERIC := Color("#b8aecf")

var symbols: PackedStringArray = []
var pip := 22.0


func _init(cost := "", size_px := 22.0) -> void:
	pip = size_px
	set_cost(cost)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	Mana.symbols_ready.connect(queue_redraw)


func set_cost(cost: String) -> void:
	symbols = parse(cost)
	custom_minimum_size = Vector2(symbols.size() * (pip + 4), pip + 4)
	queue_redraw()


static func parse(cost: String) -> PackedStringArray:
	var out := PackedStringArray()
	var re := RegEx.create_from_string("\\{([^}]+)\\}")
	for m in re.search_all(cost):
		out.append(m.get_string(1))
	return out


static func colors_for(sym: String) -> Array:
	var cols := []
	for part in sym.split("/"):
		if COLORS.has(part):
			cols.append(COLORS[part])
	return cols if cols else [GENERIC]


func _draw() -> void:
	var font := Style.font_head
	for i in symbols.size():
		var sym := symbols[i]
		var c := Vector2(i * (pip + 4) + pip / 2 + 2, size.y / 2)
		var r := pip / 2
		var tex := Mana.texture("{%s}" % sym)
		if tex:
			draw_circle(c + Vector2(0, 1.5), r, Color(0, 0, 0, 0.45))          # a little lift off the glass
			draw_texture_rect(tex, Rect2(c - Vector2(r, r), Vector2(pip, pip)), false)
			continue
		var cols := colors_for(sym)
		draw_circle(c, r + 2.5, Color(cols[0].r * 1.6, cols[0].g * 1.6, cols[0].b * 1.6, 0.35))     # glow ring
		if cols.size() > 1:
			draw_colored_polygon(_half(c, r, PI * 0.75), cols[0])
			draw_colored_polygon(_half(c, r, -PI * 0.25), cols[1])
		else:
			draw_circle(c, r, cols[0])
		var label := sym if cols[0] == GENERIC or sym.length() <= 2 and not COLORS.has(sym.left(1)) else sym.left(1)
		if COLORS.has(sym) or sym.contains("/"):
			label = ""          # coloured pips speak for themselves
		if label:
			var fs := int(pip * 0.55)
			var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, c + Vector2(-w / 2, fs * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#140a24"))


static func _half(c: Vector2, r: float, start: float) -> PackedVector2Array:
	var pts := PackedVector2Array([c])
	for k in 17:
		var a := start + PI * k / 16.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts
