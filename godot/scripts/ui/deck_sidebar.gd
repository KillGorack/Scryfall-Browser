class_name DeckSidebar
extends VBoxContainer
## // DECK as a playlist: deck picker, filter, numbered "tracks" (two-click trash, right-click for copies),
## and a readout with the card count and the deck's price.

signal entry_opened(entry: Dictionary)
signal filter_changed
signal view_toggled
signal new_requested
signal rename_requested
signal delete_requested
signal clear_requested
signal qty_prompt_requested(entry: Dictionary)

var store: DeckStore
var selected: Variant = null

var _picker: OptionButton
var _eye: Button
var _search := LineEdit.new()
var _rows := UI.vbox(2)
var _count := UI.label("0", "Big")
var _count_sub := UI.label("", "Dim")
var _price := UI.label("", "Price")
var _price_sub := UI.label("", "Dim")
var _clear: Button
var _armed: Button = null
var _filter_timer := Timer.new()
var _menu := PopupMenu.new()
var _menu_entry: Variant = null


func _init(deck_store: DeckStore) -> void:
	store = deck_store


func _ready() -> void:
	add_theme_constant_override("separation", Style.GUTTER)

	# ---- playlist panel
	var list_box := UI.vbox(10)
	var head := UI.hbox(6)
	var title := UI.section("Deck")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_eye = UI.icon_button("eye", "", func(): view_toggled.emit())
	head.add_child(_eye)
	head.add_child(UI.icon_button("plus", "New deck (Ctrl+N)", func(): new_requested.emit()))
	head.add_child(UI.icon_button("pencil", "Rename this deck", func(): rename_requested.emit()))
	head.add_child(UI.icon_button("trash-2", "Delete this deck", func(): delete_requested.emit()))
	list_box.add_child(head)
	_picker = UI.select(store.names(), store.current)
	_picker.item_selected.connect(func(i):
		Sfx.play("swoosh")
		store.switch_to(_picker.get_item_text(i)))
	list_box.add_child(_picker)
	_search.placeholder_text = "filter tracks…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _filter_timer.start())
	_search.gui_input.connect(func(e):
		if e.is_action_pressed("ui_cancel"):
			_search.clear()
			_filter_timer.start())
	list_box.add_child(_search)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	list_box.add_child(scroll)
	var playlist := UI.surface()
	playlist.size_flags_vertical = Control.SIZE_EXPAND_FILL
	playlist.add_child(list_box)
	add_child(playlist)

	# ---- readout panel
	var readout := UI.hbox(14)
	var left := UI.vbox(0)
	left.add_child(_count)
	left.add_child(_count_sub)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout.add_child(left)
	var right := UI.vbox(0)
	_price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_price_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_price)
	right.add_child(_price_sub)
	readout.add_child(right)
	var foot := UI.vbox(8)
	foot.add_child(readout)
	_clear = UI.button("Clear deck", func(): clear_requested.emit(), "Danger")
	_clear.custom_minimum_size.y = 26
	foot.add_child(_clear)
	var panel := UI.surface()
	panel.tooltip_text = "Scryfall's daily price estimates in US dollars (non-foil where there is one). No guarantee."
	panel.add_child(foot)
	add_child(panel)

	_filter_timer.one_shot = true
	_filter_timer.wait_time = 0.25
	_filter_timer.timeout.connect(func():
		refresh()
		filter_changed.emit())
	add_child(_filter_timer)
	for item in ["One more", "One fewer", "Set copies…"]:
		_menu.add_item(item)
	_menu.id_pressed.connect(_on_menu)
	add_child(_menu)

	store.changed.connect(refresh)
	store.switched.connect(_on_switched)
	Style.changed.connect(refresh)
	set_view_mode(false)
	refresh()


func words() -> PackedStringArray:
	return _search.text.to_lower().split(" ", false)


static func matches(entry: Dictionary, ws: PackedStringArray) -> bool:
	var card_name := str(entry["card"]["name"]).to_lower()
	for w in ws:
		if not card_name.contains(w):
			return false
	return true


func set_view_mode(deck_view: bool) -> void:
	_eye.tooltip_text = "Back to search (Ctrl+D)" if deck_view else "Show this deck in the results (Ctrl+D)"


func _on_switched() -> void:
	UI.set_options(_picker, store.names(), store.current)
	_search.clear()
	selected = null
	refresh()


func refresh() -> void:
	_armed = null
	for c in _rows.get_children():
		c.queue_free()
	var ws := words()
	var shown := store.deck.filter(func(e): return matches(e, ws))
	if shown.is_empty():
		var empty := UI.label("No matches." if ws else "Silence.\nDouble-click a card to drop it in,\nor paste a list (Ctrl+Shift+V).", "Muted", true)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_rows.add_child(UI.margin(empty, 6, 20))
	for i in shown.size():
		_rows.add_child(_track(i + 1, shown[i]))
	_update_total()


func _track(n: int, e: Dictionary) -> Control:
	var row := UI.hbox(0)
	var b := Button.new()
	b.theme_type_variation = "Row"
	b.toggle_mode = true
	b.button_pressed = e == selected
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 30
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var inner := UI.hbox(10)
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 10
	inner.offset_right = -8
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var idx := UI.label("%02d" % n, "Mono")
	idx.add_theme_color_override("font_color", Style.fade("neon_a", 0.7))
	idx.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(idx)
	var title_label := UI.label(str(e["card"]["name"]), "Strong" if e == selected else "")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	inner.add_child(title_label)
	if e.get("commander", false):
		var cmd := UI.label("CMDR", "MonoNeon")
		cmd.add_theme_font_size_override("font_size", Style.font_size - 4)
		cmd.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		inner.add_child(cmd)
	var qty := UI.label("×%d" % e["qty"], "MonoNeon" if e["qty"] > 1 else "Mono")
	qty.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(qty)
	b.add_child(inner)
	b.mouse_entered.connect(func(): Sfx.play("hover", 1.3))
	b.pressed.connect(func():
		selected = e
		Sfx.play("click")
		entry_opened.emit(e)
		refresh())
	b.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			_menu_entry = e
			_menu.position = DisplayServer.mouse_get_position()
			_menu.popup())
	row.add_child(b)
	var trash := UI.icon_button("trash-2", "Delete (click twice)", func(): pass)
	trash.pressed.connect(_on_trash.bind(e, trash))
	row.add_child(trash)
	return row


func _on_trash(entry: Dictionary, btn: Button) -> void:
	if _armed == btn:
		_armed = null
		Sfx.play("remove")
		store.remove(entry)
		return
	if is_instance_valid(_armed):
		_armed.theme_type_variation = "Flat"
	_armed = btn
	btn.theme_type_variation = "Armed"
	btn.tooltip_text = "Click again to delete"
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(btn) and _armed == btn:
		_armed = null
		btn.theme_type_variation = "Flat"
		btn.tooltip_text = "Delete (click twice)"


func _on_menu(id: int) -> void:
	var e: Variant = _menu_entry
	if e == null or not store.deck.has(e):
		return
	match id:
		0: store.set_qty(e, e["qty"] + 1)
		1: store.set_qty(e, e["qty"] - 1)
		2: qty_prompt_requested.emit(e)


func _update_total() -> void:
	var cards := store.count()
	_clear.visible = cards > 0
	_count.text = "%03d" % cards
	_count_sub.text = "CARDS  ·  %d UNIQUE" % store.deck.size() if cards else "EMPTY DECK"
	var pt := store.price_total()
	_price.text = "$" + _money(pt[0])
	_price_sub.text = "%d UNPRICED" % pt[1] if pt[1] else "SCRYFALL EST."
	for l in [_count_sub, _price_sub]:
		l.add_theme_font_override("font", Style.spaced(Style.font_head, 3))
		l.add_theme_font_size_override("font_size", Style.font_size - 4)


static func _money(v: float) -> String:
	var cents := int(round(v * 100))
	@warning_ignore("integer_division")
	var whole := str(cents / 100)
	var out := ""
	while whole.length() > 3:
		out = "," + whole.right(3) + out
		whole = whole.left(whole.length() - 3)
	return whole + out + ".%02d" % (cents % 100)
