class_name SheetPreview
extends Control
## One print sheet drawn to scale: the page, the printable area, the cards (images already on disk), crop marks.
## The cards are child TextureRects with the card shader, so they get the same rounded corners as everywhere
## else on screen (the PDF itself keeps the whole image).

var lay: SheetLayout
var urls: Array = []           # the cards on this sheet, one image url per slot
var _tex := {}                 # url -> Texture2D (or null while loading / when not on disk)
var _cards: Array[TextureRect] = []
var _mat := ShaderMaterial.new()


func _ready() -> void:
	clip_contents = true
	_mat.shader = Shine.SHADER          # rounded corners only: no hover shine here
	resized.connect(_refresh)


func show_sheet(layout: SheetLayout, sheet_urls: Array) -> void:
	lay = layout
	urls = sheet_urls
	for u in urls:
		if not _tex.has(u):
			_tex[u] = null
			_load(u)
	_refresh()


## Preview only uses images already cached (like the Python app); the PDF step downloads the rest.
func _load(url: String) -> void:
	if Scryfall.cached_path(url).is_empty():
		return
	var t := await Scryfall.texture(url)
	if t and is_instance_valid(self):
		_tex[url] = t
		_refresh()


func _refresh() -> void:
	_place_cards()
	queue_redraw()


## Pixels per mm and the page's top-left corner, fitting the page in this control.
func _fit() -> Array:
	var k := minf((size.x - 20) / lay.page_w, (size.y - 20) / lay.page_h)
	return [k, (size - Vector2(lay.page_w, lay.page_h) * k) / 2]


func _place_cards() -> void:
	var n := lay.per_sheet() if lay and lay.fits() and size.x >= 50 and size.y >= 50 else 0
	while _cards.size() < n:
		var r := TextureRect.new()
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_SCALE
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.material = _mat
		add_child(r)
		_cards.append(r)
	if n == 0:
		for r in _cards:
			r.visible = false
		return
	var f := _fit()
	for i in _cards.size():
		var r := _cards[i]
		var t: Texture2D = _tex.get(urls[i]) if i < n and i < urls.size() else null
		r.visible = t != null
		if t:
			r.texture = t
			r.position = f[1] + lay.slot(i) * f[0]
			r.size = Vector2(lay.card_w, lay.card_h) * f[0]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.3))
	if lay == null or size.x < 50 or size.y < 50:
		return
	var f := _fit()
	var k: float = f[0]                 # pixels per mm
	var o: Vector2 = f[1]
	var px := func(v: Vector2) -> Vector2: return o + v * k
	draw_rect(Rect2(o, Vector2(lay.page_w, lay.page_h) * k), Color.WHITE)
	draw_rect(Rect2(o, Vector2(lay.page_w, lay.page_h) * k), Color("#8a8a8a"), false, 1.0)
	if not lay.fits():
		return
	var m := lay.margin
	var corners := [Vector2(m, m), Vector2(lay.page_w - m, m), Vector2(lay.page_w - m, lay.page_h - m), Vector2(m, lay.page_h - m)]
	for i in 4:
		draw_dashed_line(px.call(corners[i]), px.call(corners[(i + 1) % 4]), Color("#b8b8c8"), 1.0, 4.0)
	for slot in lay.per_sheet():
		var r := Rect2(px.call(lay.slot(slot)), Vector2(lay.card_w, lay.card_h) * k)
		if slot >= urls.size():
			for e in [[r.position, r.position + Vector2(r.size.x, 0)], [r.position + Vector2(r.size.x, 0), r.end],
					[r.end, r.position + Vector2(0, r.size.y)], [r.position + Vector2(0, r.size.y), r.position]]:
				draw_dashed_line(e[0], e[1], Color("#d0d0d8"), 1.0, 3.0)
			continue
		if _tex.get(urls[slot]) == null:          # images are child TextureRects (see _place_cards)
			draw_rect(r, Color("#cccccc"))
			draw_rect(r, Color("#555555"), false, 1.0)
	for seg in lay.marks():
		draw_line(px.call(seg[0]), px.call(seg[1]), Color.BLACK, 1.0)
