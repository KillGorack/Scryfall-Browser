class_name CardGrid
extends ScrollContainer
## The results: card images in a wrapping grid. Click selects, double-click adds to the deck.
## Cards pop in staggered, lift and glow on hover (with the foil shine), and the selected one glows magenta.

signal card_clicked(card: Dictionary)
signal card_double_clicked(card: Dictionary)
signal more_pressed

const CELL := Vector2(146, 204)      # Scryfall "small" image size

var _flow := HFlowContainer.new()
var _message_box := UI.vbox(14)
var _message := UI.label("", "Muted", true)
var _eq := Equalizer.new(32, Vector2(260, 46))
var _more: Button
var _cells := {}                     # card id -> PanelContainer
var _selected_id := ""
var _generation := 0


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := UI.vbox(10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(box)
	_message_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_message_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_eq.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_message_box.add_child(_eq)
	_message_box.add_child(_message)
	box.add_child(UI.margin(_message_box, 30, 40))
	_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flow.alignment = FlowContainer.ALIGNMENT_CENTER
	_flow.add_theme_constant_override("h_separation", 6)
	_flow.add_theme_constant_override("v_separation", 10)
	box.add_child(UI.margin(_flow, 6, 10))
	_more = UI.button("Load more  ▾", func(): more_pressed.emit())
	_more.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_more.custom_minimum_size.x = 200
	_more.visible = false
	box.add_child(UI.margin(_more, 0, 12))


func show_message(text: String, error := false, busy := false) -> void:
	_clear()
	_message.text = text
	_message.theme_type_variation = "Error" if error else "Strong"
	_eq.visible = busy or not error
	_eq.busy = busy
	_message_box.get_parent().visible = true


func set_more(on: bool) -> void:
	_more.visible = on


func set_cards(cards: Array, label_for: Callable, keep_scroll := false) -> void:
	var scroll := scroll_vertical
	_clear()
	_message_box.get_parent().visible = false
	add_cards(cards, label_for, not keep_scroll)
	if keep_scroll:
		set_deferred("scroll_vertical", scroll)


func add_cards(cards: Array, label_for: Callable, animate := true) -> void:
	var i := 0
	for card in cards:
		if _cells.has(card["id"]):
			continue
		var cell := _make_cell(card, label_for.call(card))
		_cells[card["id"]] = cell
		_flow.add_child(cell)
		if animate and Style.animate:
			_pop_in(cell, minf(i * 0.018, 0.7))
		i += 1
	_mark()


func select(card_id: String) -> void:
	_selected_id = card_id
	_mark()


func scroll_to(card_id: String) -> void:
	var cell: Control = _cells.get(card_id)
	if cell:
		await get_tree().process_frame
		ensure_control_visible(cell)


func _clear() -> void:
	_generation += 1
	Scryfall.cancel_queued()
	for c in _flow.get_children():
		c.queue_free()
	_cells.clear()
	_more.visible = false
	scroll_vertical = 0


func _pop_in(cell: Control, delay: float) -> void:
	cell.modulate.a = 0.0
	cell.scale = Vector2(0.86, 0.86)
	cell.pivot_offset = (CELL + Vector2(16, 40)) / 2
	var tw := cell.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(cell, "modulate:a", 1.0, 0.25).set_delay(delay)
	tw.tween_property(cell, "scale", Vector2.ONE, 0.35).set_delay(delay)


func _make_cell(card: Dictionary, caption: String) -> PanelContainer:
	var cell := PanelContainer.new()
	cell.theme_type_variation = "CellIdle"
	cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var box := UI.vbox(6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(box)
	var img := TextureRect.new()
	img.custom_minimum_size = CELL
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED     # whole card, never cropped
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.pivot_offset = CELL / 2
	var placeholder := ColorRect.new()
	placeholder.color = Style.fade("neon_b", 0.08)
	placeholder.set_anchors_preset(Control.PRESET_FULL_RECT)
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.add_child(placeholder)
	box.add_child(img)
	var caption_label := UI.label(caption, "Small")
	caption_label.custom_minimum_size.x = CELL.x
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption_label.clip_text = true
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(caption_label)
	cell.gui_input.connect(_on_cell_input.bind(card))
	cell.mouse_entered.connect(_hover.bind(cell, img, caption_label, true))
	cell.mouse_exited.connect(_hover.bind(cell, img, caption_label, false))
	cell.set_meta("id", str(card["id"]))
	cell.set_meta("name", caption_label)
	Shine.attach(img, cell)
	_load_image(card, img, placeholder)
	return cell


func _hover(cell: PanelContainer, img: TextureRect, caption: Label, on: bool) -> void:
	var selected: bool = cell.get_meta("id") == _selected_id
	if not selected:
		cell.theme_type_variation = "CellHover" if on else "CellIdle"
	caption.theme_type_variation = "SmallLit" if on or selected else "Small"
	if on:
		Sfx.play("hover")
	var tw := img.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(img, "scale", Vector2(1.05, 1.05) if on else Vector2.ONE, 0.18)


func _load_image(card: Dictionary, img: TextureRect, placeholder: ColorRect) -> void:
	var url := Scryfall.image_url(Scryfall.faces(card)[0], "small")
	if url.is_empty():
		return
	var gen := _generation
	var tex := await Scryfall.texture(url)
	if gen == _generation and is_instance_valid(img) and tex:
		img.texture = tex
		var tw := placeholder.create_tween()
		tw.tween_property(placeholder, "modulate:a", 0.0, 0.2)
		tw.tween_callback(placeholder.queue_free)


func _on_cell_input(event: InputEvent, card: Dictionary) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if event.double_click:
			card_double_clicked.emit(card)
		else:
			card_clicked.emit(card)


func _mark() -> void:
	for id in _cells:
		var cell: PanelContainer = _cells[id]
		var sel: bool = id == _selected_id
		cell.theme_type_variation = "CellSelected" if sel else "CellIdle"
		(cell.get_meta("name") as Label).theme_type_variation = "SmallLit" if sel else "Small"
