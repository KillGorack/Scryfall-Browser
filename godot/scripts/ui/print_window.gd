class_name PrintWindow
extends Window
## Print sheets: pick cards and copies, choose paper and layout, see the sheets, make the PDF.
## Emits `make(items, settings)` with the chosen items; the app fetches images and writes the file.

signal make(items: Array, settings: Dictionary)

const IN := 25.4

## items: [{"title", "key", "copies", "faces": [url...] (one per printed face), "selected"}]
var items: Array
var s: Dictionary
var lay: SheetLayout
var sheet := 0

var _paper: OptionButton
var _orient: OptionButton
var _units: OptionButton
var _margin := LineEdit.new()
var _gutter := LineEdit.new()
var _margin_label := UI.label("", "Muted")
var _gutter_label := UI.label("", "Muted")
var _marks := CheckBox.new()
var _small := CheckBox.new()
var _layout_text := UI.label("", "Strong")
var _warn := UI.label("", "Muted", true)
var _summary := UI.label("")
var _sheet_text := UI.label("")
var _prev: Button
var _next: Button
var _make_btn: Button
var _preview := SheetPreview.new()
var _checks := []                 # [item, CheckBox, SpinBox]


func _init(print_items: Array, settings: Dictionary) -> void:
	items = print_items
	s = SheetLayout.settings_from(settings)
	title = "Print sheets"
	size = Vector2i(1080, 740)
	min_size = Vector2i(900, 600)
	wrap_controls = true
	transient = true
	exclusive = false


func _ready() -> void:
	close_requested.connect(queue_free)
	use_hdr_2d = true
	var bg := Background.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := UI.vbox(Style.GUTTER)
	var outer := UI.margin(root, Style.GUTTER, Style.GUTTER)
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(outer)

	var body := UI.hbox(Style.GUTTER)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# left: Cards | Paper | Layout
	var left_scroll := ScrollContainer.new()
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_scroll.custom_minimum_size.x = 400
	var left := UI.vbox(Style.GUTTER)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(left)
	body.add_child(left_scroll)
	left.add_child(_section("Cards", _cards_body(), [["All", _select_all.bind(true)], ["None", _select_all.bind(false)]]))
	left.add_child(_section("Paper", _paper_body()))
	left.add_child(_section("Layout", _layout_body()))

	# right: preview + sheet navigation
	var right := UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_preview)
	var nav := UI.hbox(10)
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	_prev = UI.icon_button("chevron-left", "Previous sheet", _step.bind(-1))
	_next = UI.icon_button("chevron-right", "Next sheet", _step.bind(1))
	_sheet_text.custom_minimum_size.x = 130
	_sheet_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav.add_child(_prev)
	nav.add_child(_sheet_text)
	nav.add_child(_next)
	right.add_child(nav)
	body.add_child(_section("Preview", right))
	body.get_child(-1).size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# bottom bar
	var bar := UI.hbox(6)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_summary)
	bar.add_child(UI.button("Cancel", queue_free))
	_make_btn = UI.button("Make PDF", _make)
	bar.add_child(_make_btn)
	var bar_panel := UI.surface(Vector2(14, 8))
	bar_panel.add_child(bar)
	root.add_child(bar_panel)

	_show_units()
	refresh()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		queue_free()


# ------------------------------------------------------------------ sections
func _section(heading: String, content: Control, links := []) -> GlassPanel:
	var box := UI.vbox(8)
	var head := UI.hbox(12)
	var h := UI.section(heading)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(h)
	for l in links:
		head.add_child(UI.link(l[0], l[1]))
	box.add_child(head)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(content)
	var p := UI.surface()
	p.add_child(box)
	return p


func _cards_body() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 230
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := UI.vbox(3)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	if items.is_empty():
		list.add_child(UI.label("The deck is empty. Add cards with Add to deck.", "Muted"))
	for it in items:
		var row := UI.hbox(8)
		var cb := CheckBox.new()
		cb.text = it["title"]
		cb.button_pressed = it["selected"]
		cb.clip_text = true
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var spin := SpinBox.new()
		spin.min_value = 0
		spin.max_value = 99
		spin.value = it["copies"]
		spin.tooltip_text = "Copies to print"
		cb.toggled.connect(func(on):
			it["selected"] = on
			spin.editable = on
			refresh())
		spin.value_changed.connect(func(v):
			it["copies"] = int(v)
			refresh())
		row.add_child(cb)
		row.add_child(spin)
		list.add_child(row)
		_checks.append([it, cb, spin])
	return scroll


func _paper_body() -> Control:
	var box := UI.vbox(4)
	var names := SheetLayout.PAPERS.map(func(p): return p[0])
	_paper = UI.select(names, s["paper"])
	_orient = UI.select(["Portrait", "Landscape"], "Landscape" if s["landscape"] else "Portrait")
	_units = UI.select(["Inches", "Millimetres"], "Inches" if s["inches"] else "Millimetres")
	_paper.item_selected.connect(func(_i): refresh())
	_orient.item_selected.connect(func(_i): refresh())
	_units.item_selected.connect(func(_i):
		s["inches"] = UI.selected_text(_units) == "Inches"
		_show_units()
		refresh())
	box.add_child(UI.label("Paper size", "Muted"))
	box.add_child(_paper)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	for pair in [["Orientation", _orient], ["Units", _units]]:
		grid.add_child(UI.label(pair[0], "Muted"))
	for o in [_orient, _units]:
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(o)
	box.add_child(grid)
	return box


func _layout_body() -> Control:
	var box := UI.vbox(6)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_child(_margin_label)
	grid.add_child(_gutter_label)
	for e in [_margin, _gutter]:
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		e.text_changed.connect(func(_t): refresh())
		e.focus_exited.connect(_show_units)
		e.gui_input.connect(_nudge_key.bind(e))
		grid.add_child(e)
	_margin.tooltip_text = "The edge of the paper your printer cannot print on. Most home printers need about 0.25 in (6 mm)."
	_gutter.tooltip_text = "0 means neighbouring cards share one cut line."
	box.add_child(grid)
	_marks.text = "Crop marks in the margins"
	_marks.button_pressed = s["crop_marks"]
	_small.text = "Smaller file (lower image quality)"
	_small.button_pressed = s["small_file"]
	_small.tooltip_text = "Uses the JPEG-size card images: about a tenth of the file size, and still fine for home play."
	for cb in [_marks, _small]:
		cb.toggled.connect(func(_on): refresh())
		box.add_child(cb)
	box.add_child(_layout_text)
	box.add_child(_warn)
	box.add_child(UI.label("Print the PDF at 100% (Actual size). Do not choose Fit to page: that shrinks the cards.", "Small", true))
	return box


# ------------------------------------------------------------------ units and numbers
func _factor() -> float:
	return IN if s["inches"] else 1.0


func _fmt(mm: float) -> String:
	var v := mm / _factor()
	var t := ("%.3f" if s["inches"] else "%.1f") % v
	t = t.rstrip("0").rstrip(".")
	return t if t else "0"


## Show the stored (mm) values in the chosen units. A box being typed in is left alone.
func _show_units() -> void:
	for pair in [[_margin, s["margin_mm"]], [_gutter, s["gutter_mm"]]]:
		if not pair[0].has_focus() or _number(pair[0].text) < 0:
			pair[0].text = _fmt(pair[1])
	var unit := "in" if s["inches"] else "mm"
	_margin_label.text = "Printer margin (%s)" % unit
	_gutter_label.text = "Gap between cards (%s)" % unit


## The number typed, or -1 if it is not one.
static func _number(text: String) -> float:
	var t := text.strip_edges().replace(",", ".")
	return maxf(0.0, t.to_float()) if t.is_valid_float() and t.to_float() >= 0 else -1.0


func _nudge_key(event: InputEvent, box: LineEdit) -> void:
	var d := 0
	if event.is_action_pressed("ui_up"):
		d = 1
	elif event.is_action_pressed("ui_down"):
		d = -1
	if d == 0:
		return
	var v := maxf(0.0, maxf(_number(box.text), 0.0) + d * (0.05 if s["inches"] else 1.0))
	box.text = str(snappedf(v, 0.001))
	box.accept_event()
	refresh()


# ------------------------------------------------------------------ cards
func _select_all(on: bool) -> void:
	for row in _checks:
		row[1].set_pressed_no_signal(on)
		row[0]["selected"] = on
		row[2].editable = on
	refresh()


## One url per printed face per copy, in order.
func flat() -> Array:
	var out := []
	for it in items:
		if it["selected"]:
			for _i in it["copies"]:
				out.append_array(it["faces"])
	return out


# ------------------------------------------------------------------ recompute
func _read_settings() -> void:
	s["paper"] = UI.selected_text(_paper)
	s["landscape"] = UI.selected_text(_orient) == "Landscape"
	s["crop_marks"] = _marks.button_pressed
	s["small_file"] = _small.button_pressed
	var m := _number(_margin.text)
	if m >= 0:
		s["margin_mm"] = m * _factor()     # text that is not a number keeps the last good value
	var g := _number(_gutter.text)
	if g >= 0:
		s["gutter_mm"] = g * _factor()


func refresh() -> void:
	if not is_node_ready():
		return
	_read_settings()
	lay = SheetLayout.new(s)
	var faces := flat()
	var sheets := lay.sheets_for(faces.size())
	sheet = clampi(sheet, 0, maxi(0, sheets - 1))
	_layout_text.text = "%d across × %d down = %d cards per sheet" % [lay.cols, lay.rows, lay.per_sheet()] if lay.fits() else ""
	var warn := ""
	if not lay.fits():
		warn = "The cards do not fit on this paper with these margins. Try a smaller margin or gap, or another paper size."
	elif s["crop_marks"] and not lay.all_marks_fit():
		warn = "There is not enough room for crop marks on the %s. Use a smaller margin or gap, or turn crop marks off." % ", ".join(lay.missing_sides())
	_warn.text = warn
	_warn.theme_type_variation = "Error" if warn else "Muted"
	if not lay.fits():
		_summary.text = ""
	elif faces.is_empty():
		_summary.text = "Choose at least one card."
	else:
		_summary.text = "%d card%s on %d sheet%s" % [faces.size(), "" if faces.size() == 1 else "s", sheets, "" if sheets == 1 else "s"]
	_sheet_text.text = "Sheet %d of %d" % [sheet + 1, sheets] if sheets else ""
	_prev.disabled = sheet <= 0
	_next.disabled = sheet >= sheets - 1
	_make_btn.disabled = not (lay.fits() and faces.size() > 0)
	var start := sheet * lay.per_sheet()
	_preview.show_sheet(lay, faces.slice(start, start + lay.per_sheet()))


func _step(d: int) -> void:
	sheet += d
	refresh()


func _make() -> void:
	refresh()
	if not (lay.fits() and flat().size() > 0):
		return
	make.emit(items.filter(func(it): return it["selected"] and it["copies"] > 0), s.duplicate())
	queue_free()
