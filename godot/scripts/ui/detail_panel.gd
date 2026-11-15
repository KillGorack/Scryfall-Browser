class_name DetailPanel
extends GlassPanel
## // INSPECT: the selected card floating over its own neon glow (holo shine follows the mouse),
## then its name with mana pips, rules text with inline symbols, stats, prices, legality chips and actions.

signal add_requested(card: Dictionary)
signal note(text: String)

const WIDTH := 372
const RARITY := {"common": Color("#c9c2d6"), "uncommon": Color("#9fd8ff"), "rare": Color("#ffd35a"),
	"mythic": Color("#ff6a2b"), "special": Color("#d77bff"), "bonus": Color("#d77bff")}
const LEGAL_FORMATS := ["standard", "pioneer", "modern", "legacy", "vintage", "commander", "pauper"]

var card: Dictionary = {}
var face := 0
var copies := 0
var commander := false

var _scroll := ScrollContainer.new()
var _box := UI.vbox(0)
var _stage: Control
var _image: TextureRect
var _halo: Panel


func _init() -> void:
	super(Vector2(18, 16))


func _ready() -> void:
	super()
	custom_minimum_size.x = WIDTH
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var room := MarginContainer.new()             # keeps content clear of the scrollbar
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.add_theme_constant_override("margin_right", 14)
	room.add_child(_box)
	_scroll.add_child(room)
	Style.changed.connect(func(): if is_node_ready(): render())
	Mana.symbols_ready.connect(_on_symbols)
	render()


func show_card(c: Dictionary, in_deck: int, is_commander: bool) -> void:
	var fresh: bool = c.get("id") != card.get("id")
	if fresh:
		face = 0
		_scroll.scroll_vertical = 0
	card = c
	copies = in_deck
	commander = is_commander
	render()
	if fresh and _stage and Style.animate:        # the new card swings in
		_image.modulate.a = 0.0
		_image.rotation = -0.06
		var tw := _image.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_image, "modulate:a", 1.0, 0.25)
		tw.tween_property(_image, "rotation", 0.0, 0.45)


func clear() -> void:
	card = {}
	render()


func _process(_delta: float) -> void:
	if _image == null or not is_instance_valid(_image) or not Style.animating():
		return
	if _halo:      # no glow until the card itself is there (alone it is just a pink slab)
		_halo.modulate.a = 0.75 + 0.25 * Style.beat if _image.texture else 0.0


func render() -> void:
	for c in _box.get_children():
		c.queue_free()
	_image = null
	_halo = null
	_box.add_child(_header("Inspect"))
	if card.is_empty():
		var empty := UI.label("Pick a card.\nIt shows up here, large.", "Muted", true)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_box.add_child(_gap(80))
		_box.add_child(empty)
		return
	var fs := Scryfall.faces(card)
	var f: Dictionary = fs[face % fs.size()]

	_box.add_child(_build_stage(Scryfall.image_url(f, "normal")))
	_box.add_child(_gap(18))

	# name + pips
	var title_row := UI.hbox(8)
	var title := UI.label(f.get("name", card.get("name", "")), "Title", true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var cost := str(f.get("mana_cost", ""))
	if cost:
		var pips := ManaCost.new(cost, 20.0)
		pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(pips)
	_box.add_child(title_row)
	var type_line := UI.label(str(f.get("type_line", card.get("type_line", ""))).to_upper(), "Dim", true)
	type_line.add_theme_font_override("font", Style.spaced(Style.font_head, 2))
	type_line.add_theme_font_size_override("font_size", Style.font_size - 4)
	_box.add_child(type_line)
	_box.add_child(_gap(10))
	_box.add_child(_rule())

	if f.get("oracle_text"):
		var rt := RichTextLabel.new()
		rt.bbcode_enabled = true
		rt.fit_content = true
		rt.scroll_active = false
		rt.selection_enabled = true
		Mana.fill_rich(rt, str(f["oracle_text"]))
		_box.add_child(_gap(10))
		_box.add_child(rt)
	if f.get("flavor_text"):
		_box.add_child(_gap(8))
		_box.add_child(UI.label(str(f["flavor_text"]), "Flavor", true))

	var stat := ""
	if f.get("power") != null and f.get("toughness") != null:
		stat = "%s / %s" % [f["power"], f["toughness"]]
	elif f.get("loyalty"):
		stat = "LOYALTY %s" % f["loyalty"]
	if stat:
		var pill := PanelContainer.new()
		pill.theme_type_variation = "Pill"
		pill.size_flags_horizontal = Control.SIZE_SHRINK_END
		var s := UI.label(stat, "MonoNeon")
		s.add_theme_font_size_override("font_size", Style.font_size + 6)
		pill.add_child(s)
		_box.add_child(_gap(12))
		_box.add_child(pill)

	_box.add_child(_gap(16))
	_box.add_child(_header("Data"))
	_box.add_child(_gap(6))
	_box.add_child(_meta_grid(f))

	var prices: Dictionary = card.get("prices", {}) if card.get("prices") is Dictionary else {}
	if prices.get("usd") or prices.get("usd_foil"):
		var row := UI.hbox(18)
		if prices.get("usd"):
			row.add_child(_price("USD", prices["usd"], "Price"))
		if prices.get("usd_foil"):
			row.add_child(_price("FOIL", prices["usd_foil"], "MonoNeon"))
		_box.add_child(_gap(12))
		_box.add_child(row)

	var legal := []
	var legalities: Dictionary = card.get("legalities", {}) if card.get("legalities") is Dictionary else {}
	for fmt in LEGAL_FORMATS:
		if legalities.get(fmt) == "legal":
			legal.append(fmt)
	if legal:
		var chips := HFlowContainer.new()
		chips.add_theme_constant_override("h_separation", 6)
		chips.add_theme_constant_override("v_separation", 6)
		for fmt in legal:
			var chip := PanelContainer.new()
			chip.theme_type_variation = "Chip"
			var l := UI.label(fmt.to_upper(), "Dim")
			l.add_theme_font_override("font", Style.spaced(Style.font_head, 2))
			l.add_theme_font_size_override("font_size", Style.font_size - 4)
			l.add_theme_color_override("font_color", Style.soft("neon_a", 0.3))
			chip.add_child(l)
			chips.add_child(chip)
		_box.add_child(_gap(14))
		_box.add_child(chips)

	# actions
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 8)
	var add := UI.button("+ Deck (%d)" % copies if copies else "+ Add to deck", func(): add_requested.emit(card))
	actions.add_child(add)
	if fs.size() > 1:
		actions.add_child(UI.button("⟲ Flip", _flip))
	var uri: String = card.get("scryfall_uri", "")
	if uri:
		actions.add_child(UI.button("Scryfall ↗", func(): OS.shell_open(uri)))
	actions.add_child(UI.button("Copy", _copy_name))
	_box.add_child(_gap(18))
	_box.add_child(actions)
	_box.add_child(_gap(8))


func _build_stage(url: String) -> Control:
	const ROOM := 22.0          # space around the card for its glow, every side
	const SCROLL_ROOM := 14.0   # the strip kept free for the scrollbar (see _ready)
	var w := WIDTH - 2 * pad.x - SCROLL_ROOM - 2 * ROOM
	var h := w * 680.0 / 488.0
	_stage = Control.new()
	_stage.custom_minimum_size = Vector2(w + 2 * ROOM, h + 2 * ROOM)
	_halo = Panel.new()
	var halo_box := Style.box(Color(0, 0, 0, 0.0), 16, 0, Color.TRANSPARENT, 0, Style.glow("neon_b", 1.3) * Color(1, 1, 1, 0.55), 20)
	_halo.add_theme_stylebox_override("panel", halo_box)
	_halo.size = Vector2(w - 12, h - 12)
	_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_halo.modulate.a = 0.0
	_stage.add_child(_halo)
	_image = TextureRect.new()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED       # whole card, scaled evenly
	_image.size = Vector2(w, h)
	_image.pivot_offset = Vector2(w, h) / 2
	_image.mouse_filter = Control.MOUSE_FILTER_PASS
	Shine.attach(_image, _image)
	_stage.add_child(_image)
	# centre on the panel, not on the stage: the stage ends SCROLL_ROOM short of the panel's right side
	var place := func():
		var at := Vector2((_stage.size.x + SCROLL_ROOM - w) / 2, ROOM)
		_image.position = at
		_halo.position = at + Vector2(6, 6)
	_stage.resized.connect(place)
	place.call()
	_load_big(_image, url, str(card["id"]))
	return _stage


func _meta_grid(f: Dictionary) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 4)
	var rarity := str(card.get("rarity", ""))
	var rows := [
		["SET", "%s  ·  %s" % [str(card.get("set", "")).to_upper(), card.get("set_name", "")]],
		["NO.", "#%s" % card.get("collector_number", "")],
		["RARITY", rarity.to_upper()],
	]
	var artist: String = f.get("artist", card.get("artist", ""))
	if artist:
		rows.append(["ARTIST", artist])
	if commander:
		rows.push_front(["ROLE", "COMMANDER"])
	for r in rows:
		var k := UI.label(r[0], "Dim")
		k.add_theme_font_override("font", Style.spaced(Style.font_head, 2))
		k.add_theme_font_size_override("font_size", Style.font_size - 4)
		k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(k)
		var v := UI.label(r[1], "Mono", true)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if r[0] == "RARITY" and RARITY.has(rarity):
			var col: Color = RARITY[rarity]
			if Style.is_light():
				col = col.darkened(0.5)
			elif not Style.calm():
				col = Color(col.r * 1.4, col.g * 1.4, col.b * 1.4)
			v.add_theme_color_override("font_color", col)
		elif r[0] == "ROLE":
			v.theme_type_variation = "MonoNeon"
		grid.add_child(v)
	return grid


func _price(tag: String, value: Variant, variation: String) -> Control:
	var col := UI.vbox(0)
	var k := UI.label(tag, "Dim")
	k.add_theme_font_override("font", Style.spaced(Style.font_head, 3))
	k.add_theme_font_size_override("font_size", Style.font_size - 4)
	col.add_child(k)
	col.add_child(UI.label("$" + str(value), variation))
	return col


func _header(text: String) -> Control:
	var row := UI.hbox(10)
	row.add_child(UI.section(text))
	var line := _rule()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row


## A 1px line fading from neon to nothing.
func _rule() -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Style.glow("neon_a", 1.5))
	g.set_color(1, Style.fade("neon_b", 0.0))
	var tex := GradientTexture1D.new()
	tex.gradient = g
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.custom_minimum_size = Vector2(10, 1)
	return r


func _gap(h: float) -> Control:
	var g := Control.new()
	g.custom_minimum_size.y = h
	return g


func _load_big(rect: TextureRect, url: String, card_id: String) -> void:
	if url.is_empty():
		return
	var tex := await Scryfall.texture(url, true)
	if is_instance_valid(rect) and tex and card.get("id") == card_id:
		rect.texture = tex
		if _halo and not Style.animating():
			_halo.modulate.a = 1.0


## New symbol images arrived: redraw the rules text if this card uses any (the cost redraws itself).
func _on_symbols() -> void:
	if card.is_empty():
		return
	var f: Dictionary = Scryfall.faces(card)[face % Scryfall.faces(card).size()]
	if Mana.symbols_in(str(f.get("oracle_text", ""))).size() > 0:
		var keep := _scroll.scroll_vertical
		render()
		_scroll.set_deferred("scroll_vertical", keep)


func _flip() -> void:
	face += 1
	Sfx.play("swoosh")
	render()


func _copy_name() -> void:
	DisplayServer.clipboard_set(card.get("name", ""))
	note.emit("Copied “%s”" % card.get("name", ""))
