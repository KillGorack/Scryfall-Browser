extends Node
## Scryfall's own mana / card symbols ({W}, {2}, {T}, {U/B} ...), the real artwork.
## The symbol list comes from /symbology once (cached as user://symbology.json); each SVG is downloaded the
## first time it is needed (cached like card images) and rasterised here. Until a symbol is ready, callers
## get null and draw a fallback; `symbols_ready` fires when new ones arrive so they can redraw.
##   var tex := Mana.texture("{W}")       # Texture2D or null (and starts loading it)
##   Mana.fill_rich(rich_text_label, "Flying\n{T}: Add {G}.")

signal symbols_ready

const LIST := "user://symbology.json"
const PX := 128                 # raster size; drawn smaller, so it stays crisp when zoomed

var _uris := {}                 # "{W}" -> svg url
var _textures := {}             # "{W}" -> Texture2D
var _loading := {}              # "{W}" -> true
var _list_state := 0            # 0 not loaded, 1 loading, 2 ready
var _pending: Array[String] = []
var _emit_queued := false


func _ready() -> void:
	var cached: Variant = Settings.read_json(LIST, {})
	if cached is Dictionary and not cached.is_empty():
		_uris = cached
		_list_state = 2


func texture(sym: String) -> Texture2D:
	if _textures.has(sym):
		return _textures[sym]
	if not _loading.has(sym):
		_loading[sym] = true
		_load(sym)
	return null


## All symbols in a text, e.g. "{2}{W}: Draw" -> ["{2}", "{W}"].
func symbols_in(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for m in RegEx.create_from_string("\\{[^}]+\\}").search_all(text):
		out.append(m.get_string(0))
	return out


## Writes `text` into a RichTextLabel with every {X} as an inline symbol image (or a coloured chip until
## the image has loaded). Clears the label first.
func fill_rich(rt: RichTextLabel, text: String, size := 0) -> void:
	rt.clear()
	var px := size if size > 0 else Style.font_size + 3
	var re := RegEx.create_from_string("\\{[^}]+\\}")
	var at := 0
	for m in re.search_all(text):
		rt.add_text(text.substr(at, m.get_start() - at))
		var sym := m.get_string(0)
		var tex := texture(sym)
		if tex:
			rt.add_image(tex, px, px, Color.WHITE, INLINE_ALIGNMENT_CENTER)
		else:
			var inner := sym.substr(1, sym.length() - 2)
			rt.append_text("[bgcolor=#%s][color=#140a24][b] %s [/b][/color][/bgcolor]"
				% [ManaCost.colors_for(inner)[0].to_html(false), inner])
		at = m.get_end()
	rt.add_text(text.substr(at))


func _load(sym: String) -> void:
	if _list_state != 2:
		_pending.append(sym)
		if _list_state == 0:
			_fetch_list()
		return
	var url: String = _uris.get(sym, "")
	if url.is_empty():
		return                                   # not a symbol Scryfall knows: the fallback stays
	var path := await Scryfall.fetch(url, true)
	if path.is_empty():
		_loading.erase(sym)                      # try again next time it is asked for
		return
	var img := Image.new()
	var data := FileAccess.get_file_as_bytes(path)
	if img.load_svg_from_buffer(data, PX / 100.0) != OK:     # Scryfall's symbols are 100 x 100 viewBoxes
		return
	_textures[sym] = ImageTexture.create_from_image(img)
	if not _emit_queued:                         # one redraw for a burst of symbols
		_emit_queued = true
		_emit_ready.call_deferred()


func _emit_ready() -> void:
	_emit_queued = false
	symbols_ready.emit()


func _fetch_list() -> void:
	_list_state = 1
	var data: Dictionary = await Scryfall.get_json(Scryfall.API + "/symbology")
	if data.get("object") == "error":
		_list_state = 0
		for s in _pending:
			_loading.erase(s)
		_pending.clear()
		return
	for entry in data.get("data", []):
		if entry is Dictionary and entry.get("svg_uri"):
			_uris[str(entry["symbol"])] = str(entry["svg_uri"])
	Settings.write_json(LIST, _uris)
	_list_state = 2
	var waiting := _pending.duplicate()
	_pending.clear()
	for s in waiting:
		_load(s)
