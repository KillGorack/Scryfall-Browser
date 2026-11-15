extends Control
## SCRYFALL//BROWSER in NEON//GRID dress. Search Scryfall with its normal syntax (t:dragon c:r,
## "lightning bolt", set:lea ...), click a card to inspect it, double-click to drop it in the deck.
##
## Layout: logo + search + tools on top; deck playlist | results | inspect; a status strip with an EQ below.
## Shortcuts: Ctrl+F search · Ctrl+B deck · Ctrl+I inspect · Ctrl+D deck view · Ctrl+N new deck ·
## Ctrl+P print · Ctrl+Shift+V paste deck · Ctrl+K palette · Ctrl +/-/0 text size · Esc clears the search.

const SIDEBAR_W := 310
const SIDEBAR_MIN := 240
const SIDEBAR_MAX := 560
const SORTS := {"Name": "name", "Price": "usd", "Released": "released", "Color": "color", "Rarity": "rarity", "Mana value": "cmc"}
const SORT_CHIPS := {"Name": "NAME", "Price": "$$$", "Released": "DATE", "Color": "COLOR", "Rarity": "RARITY", "Mana value": "CMC"}
const CREDIT := "Proxy sheets for personal play  ·  card images from Scryfall  ·  Magic: The Gathering is © Wizards of the Coast"

var store := DeckStore.new()
var cards: Array = []
var deck_view := false
var query := ""
var last_query := ""
var next_page := ""
var total := 0
var selected: Dictionary = {}
var token := 0
var sort_key := "Name"
var _refreshing := false

var sidebar: DeckSidebar
var splitter: Splitter
var grid: CardGrid
var detail: DetailPanel
var search := LineEdit.new()
var search_glass: GlassPanel
var results_title := UI.section("Results")
var count_label := UI.label("", "MonoNeon")
var status := UI.label("", "Mono")
var logo := UI.label("SCRYFALL", "Logo")
var palette_btn: Button
var sound_btn: Button
var deck_btn: Button
var details_btn: Button
var _status_timer := Timer.new()
var _intro: Array[Control] = []


func _ready() -> void:
	get_window().title = "SCRYFALL//BROWSER"
	get_window().min_size = Vector2i(980, 620)
	_restore_window()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	sort_key = str(Settings.get_value("sort", "Name"))
	if not SORTS.has(sort_key):
		sort_key = "Name"

	add_child(_environment())
	var bg := Background.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := UI.vbox(Style.GUTTER)
	var outer := UI.margin(root, 18, 16)
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(outer)
	root.add_child(_build_header())

	var body := UI.hbox(0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	sidebar = DeckSidebar.new(store)
	sidebar.custom_minimum_size.x = clampi(int(Settings.get_value("sidebar_w", SIDEBAR_W)), SIDEBAR_MIN, SIDEBAR_MAX)
	sidebar.visible = not Settings.get_value("deck_hidden", false)
	body.add_child(sidebar)
	splitter = Splitter.new()
	splitter.dragged.connect(_drag_sidebar)
	splitter.released.connect(func(): Settings.put("sidebar_w", int(sidebar.custom_minimum_size.x)))
	splitter.visible = sidebar.visible
	body.add_child(splitter)
	var center := _build_results()
	body.add_child(center)
	var gap := Control.new()
	gap.custom_minimum_size.x = Style.GUTTER
	body.add_child(gap)
	detail = DetailPanel.new()
	detail.visible = not Settings.get_value("details_hidden", false)
	gap.visible = detail.visible
	detail.visibility_changed.connect(func(): gap.visible = detail.visible)
	body.add_child(detail)
	root.add_child(_build_footer())
	_intro = [root.get_child(0), sidebar, center, detail, root.get_child(2)]

	var crt := CrtOverlay.new()
	crt.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(crt)

	# wiring
	grid.card_clicked.connect(func(c):
		Sfx.play("click", 1.2)
		select_card(c))
	grid.card_double_clicked.connect(add_card)
	grid.more_pressed.connect(load_more)
	detail.add_requested.connect(add_card)
	detail.note.connect(note)
	sidebar.entry_opened.connect(func(e): open_from_deck(e["card"]))
	sidebar.filter_changed.connect(func():
		if deck_view or sidebar.words():
			show_deck())
	sidebar.view_toggled.connect(toggle_deck_view)
	sidebar.new_requested.connect(new_deck)
	sidebar.rename_requested.connect(rename_deck)
	sidebar.delete_requested.connect(delete_deck)
	sidebar.clear_requested.connect(clear_deck)
	sidebar.qty_prompt_requested.connect(ask_qty)
	store.changed.connect(_on_deck_changed)
	store.switched.connect(_on_deck_switched)
	_status_timer.one_shot = true
	_status_timer.timeout.connect(func(): status.text = "READY")
	add_child(_status_timer)
	status.text = "READY"

	show_welcome()
	_update_toggle_tips()
	_play_intro()
	_flicker_loop()
	search.grab_focus.call_deferred()
	if OS.get_cmdline_user_args().has("--screenshot"):
		_screenshot.call_deferred()


## Real bloom: 2D renders in HDR (project setting), and anything brighter than 1.0 glows.
func _environment() -> WorldEnvironment:
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.0
	env.glow_intensity = 0.75
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for i in 7:
		env.set_glow_level(i, 1.0 if i in [1, 2, 3, 4, 5] else 0.0)
	var we := WorldEnvironment.new()
	we.environment = env
	Style.changed.connect(func(): env.glow_enabled = not Style.calm())
	env.glow_enabled = not Style.calm()
	return we


func _build_header() -> Control:
	var head := UI.hbox(18)
	# logo: SCRYFALL in Monoton neon, BROWSER underneath, spaced out
	var brand := UI.vbox(-6)
	brand.add_child(logo)
	var sub := UI.label("BROWSER  //  v" + Settings.version(), "LogoSub")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	brand.add_child(sub)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(brand)

	# search: a glowing command line
	search_glass = UI.surface(Vector2(16, 6), true)
	search_glass.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_glass.size_flags_vertical = Control.SIZE_FILL
	var line := UI.hbox(10)
	var prompt := UI.label(">", "MonoNeon")
	prompt.add_theme_font_size_override("font_size", Style.font_size + 8)
	line.add_child(prompt)
	search.theme_type_variation = "Search"
	search.placeholder_text = "SEARCH"
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.clear_button_enabled = true
	search.text_submitted.connect(func(t):
		if t.strip_edges():
			Sfx.play("click", 0.8)
			run_search(t)
		else:
			clear_results())
	search.gui_input.connect(func(e):
		if e.is_action_pressed("ui_cancel"):
			clear_search()
			search.accept_event())
	search.focus_entered.connect(func(): search_glass.set_focus_glow(true))
	search.focus_exited.connect(func(): search_glass.set_focus_glow(false))
	line.add_child(search)
	var enter := UI.label("⏎ ENTER", "Dim")
	enter.add_theme_font_override("font", Style.spaced(Style.font_head, 2))
	enter.add_theme_font_size_override("font_size", Style.font_size - 4)
	line.add_child(enter)
	search_glass.add_child(_centered(line))
	head.add_child(search_glass)

	# tools
	var tools := UI.hbox(2)
	tools.add_child(UI.icon_button("clipboard-paste", "Load a deck from the clipboard (Ctrl+Shift+V): copy a list from MOXGATE, Moxfield…", paste_deck))
	tools.add_child(UI.icon_button("printer", "Print sheets: the deck as a PDF (Ctrl+P)", open_print))
	tools.add_child(VSeparator.new())
	deck_btn = UI.icon_button("panel-left", "", toggle_deck)
	tools.add_child(deck_btn)
	details_btn = UI.icon_button("panel-right", "", toggle_details)
	tools.add_child(details_btn)
	tools.add_child(VSeparator.new())
	var pad := Control.new()
	pad.custom_minimum_size.x = 6
	tools.add_child(pad)
	palette_btn = Button.new()
	palette_btn.theme_type_variation = "Chip"
	palette_btn.focus_mode = Control.FOCUS_NONE
	palette_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	palette_btn.custom_minimum_size.x = 84
	palette_btn.pressed.connect(cycle_palette)
	tools.add_child(palette_btn)
	tools.add_child(_build_fx_menu())
	sound_btn = UI.icon_button("volume-2" if Sfx.enabled else "volume-x", "", toggle_sound)
	tools.add_child(sound_btn)
	tools.add_child(VSeparator.new())
	var quit := UI.icon_button("x", "Exit", quit_app)
	quit.theme_type_variation = "Close"
	tools.add_child(quit)
	var tools_glass := UI.surface(Vector2(10, 6))
	tools_glass.size_flags_vertical = Control.SIZE_FILL
	tools_glass.add_child(_centered(tools))
	head.add_child(tools_glass)
	return head


## Vertically centres `row` inside a panel that may be taller than it (the header panels share one height).
func _centered(row: Control) -> Control:
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	return v


func _build_results() -> Control:
	var glass := UI.surface(Vector2(14, 14))
	glass.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := UI.vbox(10)
	var head := UI.hbox(10)
	head.add_child(results_title)
	count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(count_label)
	var group := ButtonGroup.new()
	for key in SORTS:
		var chip := Button.new()
		chip.text = SORT_CHIPS[key]
		chip.theme_type_variation = "Chip"
		chip.toggle_mode = true
		chip.button_group = group
		chip.button_pressed = key == sort_key
		chip.focus_mode = Control.FOCUS_NONE
		chip.tooltip_text = "Sort by " + key.to_lower()
		chip.pressed.connect(func():
			sort_key = key
			Settings.put("sort", key)
			Sfx.play("click", 1.6)
			if deck_view:
				show_deck(true)
			elif query:
				run_search(query))
		head.add_child(chip)
	box.add_child(head)
	grid = CardGrid.new()
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(grid)
	glass.add_child(box)
	return glass


func _build_footer() -> Control:
	var glass := UI.surface(Vector2(14, 6))
	var row := UI.hbox(14)
	var eq := Equalizer.new(18, Vector2(96, 16))
	eq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(eq)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(status)
	var keys := UI.label("CTRL+F SEARCH   CTRL+B DECK   CTRL+I INSPECT   CTRL+D DECK VIEW   CTRL+K PALETTE   F11 FULL SCREEN", "Dim")
	keys.add_theme_font_override("font", Style.spaced(Style.font_head, 2))
	keys.add_theme_font_size_override("font_size", Style.font_size - 4)
	keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(keys)
	glass.add_child(row)
	return glass


## The gear: which background, and the effects switches.
func _build_fx_menu() -> Button:
	var menu := PopupMenu.new()
	var btn := UI.icon_button("settings", "Background and effects", func(): pass)
	btn.add_child(menu)
	var flags := [["animate", "Animate (the beat, the grid)"], ["shine", "Holo shine on cards"], ["crt", "CRT scanlines"]]
	var fill := func():
		menu.clear()
		for i in Style.BACKGROUNDS.size():
			menu.add_radio_check_item(Style.BACKGROUNDS[i].to_upper(), i)
			menu.set_item_checked(i, Style.BACKGROUNDS[i] == Style.background)
		menu.add_separator()
		for i in flags.size():
			menu.add_check_item(flags[i][1], 100 + i)
			menu.set_item_checked(menu.get_item_index(100 + i), Style.get(flags[i][0]))
		if Style.calm():             # a calm palette keeps all of this off; say so instead of pretending
			for i in menu.item_count:
				if not menu.is_item_separator(i) and menu.get_item_id(i) != 101:
					menu.set_item_disabled(i, true)
			menu.add_separator()
			menu.add_item("%s is a calm palette: effects stay off" % Style.palette, 999)
			menu.set_item_disabled(menu.get_item_index(999), true)
	menu.id_pressed.connect(func(id):
		Sfx.play("swoosh")
		if id < Style.BACKGROUNDS.size():
			Style.set_background(Style.BACKGROUNDS[id])
			note("BACKGROUND → " + Style.background.to_upper())
		else:
			var key: String = flags[id - 100][0]
			Style.set_flag(key, not Style.get(key)))
	btn.pressed.connect(func():
		fill.call()
		menu.position = Vector2i(btn.get_screen_position() + Vector2(btn.size.x - 260, btn.size.y + 8))
		menu.popup())
	return btn


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed):
		return
	var k: int = event.keycode
	var handled := true
	if k == KEY_V and event.shift_pressed:
		paste_deck()
	elif event.shift_pressed and k not in [KEY_PLUS, KEY_EQUAL]:
		handled = false
	elif k == KEY_F:
		search.grab_focus()
		search.select_all()
	elif k == KEY_B:
		toggle_deck()
	elif k == KEY_I:
		toggle_details()
	elif k == KEY_P:
		open_print()
	elif k == KEY_N:
		new_deck()
	elif k == KEY_D:
		toggle_deck_view()
	elif k == KEY_K:
		cycle_palette()
	elif k in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD]:
		zoom(1)
	elif k in [KEY_MINUS, KEY_KP_SUBTRACT]:
		zoom(-1)
	elif k in [KEY_0, KEY_KP_0]:
		zoom(0)
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		var w := get_window()
		if w.mode == Window.MODE_FULLSCREEN:
			Settings.put("fullscreen", true)
			return
		Settings.put("fullscreen", false)
		Settings.put("window", {"x": w.position.x, "y": w.position.y, "w": w.size.x, "h": w.size.y,
			"max": w.mode == Window.MODE_MAXIMIZED})


func toggle_fullscreen() -> void:
	var w := get_window()
	w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
	Sfx.play("swoosh")


## The exit button: closes like the window's own close box (so the window size and place are saved).
func quit_app() -> void:
	_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	get_tree().quit()


func _restore_window() -> void:
	var saved: Variant = Settings.get_value("window")
	if not saved is Dictionary:
		get_window().size = Vector2i(1440, 900)
		get_window().move_to_center()
		return
	var w := get_window()
	w.size = Vector2i(int(saved.get("w", 1440)), int(saved.get("h", 900)))
	w.position = Vector2i(int(saved.get("x", 0)), int(saved.get("y", 0)))
	if saved.get("max", false):
		w.mode = Window.MODE_MAXIMIZED
	if Settings.get_value("fullscreen", false):
		w.mode = Window.MODE_FULLSCREEN


# ------------------------------------------------------------------ status strip
## A message in the status strip. seconds = 0 keeps it.
func note(text: String, tone := "Muted", seconds := 3.0) -> void:
	status.text = text.to_upper()
	status.theme_type_variation = "Error" if tone == "Error" else "Mono"
	status.tooltip_text = text
	if tone == "Error":
		Sfx.play("error")
	_status_timer.stop()
	if seconds > 0:
		_status_timer.start(seconds)


# ------------------------------------------------------------------ show
func _play_intro() -> void:
	if not Style.animate:
		return
	for i in _intro.size():
		var c := _intro[i]
		c.modulate.a = 0.0
		var tw := c.create_tween()
		tw.tween_interval(0.08 + i * 0.09)
		tw.tween_property(c, "modulate:a", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	Sfx.play("swoosh", 0.8)


## The logo is a neon sign: now and then it stutters.
func _flicker_loop() -> void:
	while is_inside_tree():
		await get_tree().create_timer(randf_range(3.0, 9.0)).timeout
		if not Style.animating():
			continue
		for i in randi_range(2, 4):
			logo.modulate.a = randf_range(0.15, 0.5)
			await get_tree().create_timer(randf_range(0.03, 0.08)).timeout
			logo.modulate.a = 1.0
			await get_tree().create_timer(randf_range(0.03, 0.12)).timeout

# ------------------------------------------------------------------ searching
func run_search(q: String) -> void:
	q = q.strip_edges()
	if q.is_empty():
		return
	query = q
	last_query = q
	results_title.text = "// RESULTS"
	count_label.text = ""
	deck_view = false
	sidebar.set_view_mode(false)
	Settings.put("sort", sort_key)
	token += 1
	cards = []
	next_page = ""
	grid.set_more(false)
	set_selected({})
	grid.show_message("SCANNING THE MULTIVERSE…", false, true)
	note("Searching…", "Muted", 0)
	_fetch_page(Scryfall.search_url(q, SORTS[sort_key]), token, true)


func load_more() -> void:
	if next_page:
		var url := next_page
		next_page = ""
		grid.set_more(false)
		note("Loading…", "Muted", 0)
		_fetch_page(url, token, false)


func _fetch_page(url: String, t: int, first: bool) -> void:
	var data: Dictionary = await Scryfall.get_json(url)
	if t != token:
		return                          # a newer search replaced this one
	if data.get("object") == "error":
		var msg := str(data.get("details", "Search failed."))
		if first:
			grid.show_message(msg, true)
		count_label.text = ""
		note(msg.left(90), "Error", 6)
		return
	var new: Array = data.get("data", [])
	total = int(data.get("total_cards", new.size()))
	cards += new
	next_page = str(data.get("next_page", "")) if data.get("has_more") else ""
	grid.set_more(not next_page.is_empty())
	note("%d of %d cards" % [cards.size(), total], "Muted", 0)
	count_label.text = "%d / %d" % [cards.size(), total]
	if first and new:
		Sfx.play("wub")
	if first:
		grid.set_cards(new, _caption)
		if not cards.is_empty():
			select_card(cards[0], false)
		else:
			grid.show_message("No cards matched that search.")
	else:
		grid.add_cards(new, _caption)


func _caption(card: Dictionary) -> String:
	var n := store.copies(card) if deck_view else 0
	return "%d×  %s" % [n, card["name"]] if n else str(card["name"])


func show_welcome() -> void:
	results_title.text = "// RESULTS"
	count_label.text = ""
	grid.show_message("TYPE A SEARCH UP TOP, HIT ENTER.\n\n"
		+ "t:dragon c:r      “lightning bolt”      set:lea r:rare\n"
		+ "full syntax: scryfall.com/docs/syntax\n\n"
		+ "Esc on an empty search clears the results.")


## Esc: clear the box; Esc again (box already empty) clears the results too.
func clear_search() -> void:
	if search.text:
		search.clear()
	else:
		clear_results()


func clear_results() -> void:
	token += 1
	deck_view = false
	sidebar.set_view_mode(false)
	query = ""
	cards = []
	next_page = ""
	grid.set_more(false)
	set_selected({})
	note("")
	show_welcome()


# ------------------------------------------------------------------ selection / detail
## Show a card in the detail panel. A click (reveal) also opens the panel if it is hidden.
func select_card(card: Dictionary, reveal := true) -> void:
	if reveal and not detail.visible:
		toggle_details()
	set_selected(card)


func set_selected(card: Dictionary) -> void:
	selected = card
	grid.select(str(card.get("id", "")))
	if card.is_empty():
		detail.clear()
	else:
		var e: Variant = store.entry_for(card)
		detail.show_card(card, store.copies(card), e != null and e.get("commander", false))


## A click in the deck list: show it large on the right AND in the center (the deck, with it highlighted).
func open_from_deck(card: Dictionary) -> void:
	if not deck_view:
		show_deck()
	select_card(card)
	grid.scroll_to(str(card["id"]))


# ------------------------------------------------------------------ deck view
func toggle_deck_view() -> void:
	if deck_view:
		if last_query:
			run_search(last_query)
		else:
			clear_results()
	else:
		show_deck()


## The deck in the results area, narrowed by whatever is typed in Search deck.
func show_deck(keep_scroll := false) -> void:
	token += 1
	deck_view = true
	results_title.text = "// " + store.current.to_upper()
	count_label.text = "%d CARDS" % store.count()
	sidebar.set_view_mode(true)
	next_page = ""
	grid.set_more(false)
	var ws := sidebar.words()
	if sort_key == "Released" and not _refreshing and store.deck.any(func(e): return not e["card"].has("released_at")):
		_refresh_dates()
	var entries := DeckSort.sort_entries(store.deck.filter(func(e): return DeckSidebar.matches(e, ws)), sort_key)
	cards = entries.map(func(e): return e["card"])
	if store.deck.is_empty():
		grid.show_message("“%s” is empty.\n\nSearch for cards and double-click to add them, or paste a list (Ctrl+Shift+V)." % store.current)
		note("")
		return
	if cards.is_empty():
		grid.show_message("No cards in “%s” match “%s”." % [store.current, " ".join(ws)])
		note("")
		return
	var shown := "%d of %d shown" % [entries.size(), store.deck.size()] if ws else "%d cards (%d unique)" % [store.count(), cards.size()]
	note("%s: %s" % [store.current, shown], "Muted", 0)
	grid.set_cards(cards, _caption, keep_scroll)
	grid.select(str(selected.get("id", "")))


## Older deck entries have no release date: look them up once, then the DATE sort works.
func _refresh_dates() -> void:
	_refreshing = true
	note("Looking up release dates…", "Muted", 0)
	var n: int = await store.refresh_missing("released_at")
	_refreshing = false
	if n < 0:
		note("Couldn't reach Scryfall to look up release dates.", "Error", 6)
	else:
		note("Updated %d cards (release dates and prices)" % n, "Muted", 5)


# ------------------------------------------------------------------ deck editing
func add_card(card: Dictionary) -> void:
	store.add(card)
	Sfx.play("add")
	note("Added %s  ·  deck: %d cards" % [card["name"], store.count()])


func _on_deck_changed() -> void:
	if deck_view:
		show_deck(true)
	if not selected.is_empty():
		set_selected(selected)


func _on_deck_switched() -> void:
	Settings.put("deck", store.current)
	if not selected.is_empty():
		set_selected(selected)
	if deck_view:
		show_deck()
	note("Deck: " + store.current)


func new_deck() -> void:
	var deck_name := await UI.prompt(self, "New deck", "Name", store.unique_name("Deck"), "Create")
	if deck_name:
		store.new_deck(deck_name)


func rename_deck() -> void:
	var deck_name := await UI.prompt(self, "Rename deck", "Name", store.current)
	if deck_name and deck_name != store.current:
		store.rename(deck_name)


func delete_deck() -> void:
	var gone := store.current
	if await UI.ask(self, "Delete deck?", "“%s” (%d cards) will be removed. This can't be undone." % [gone, store.count()], "Delete", true):
		store.delete_current()
		note("Deleted “%s”" % gone)


func clear_deck() -> void:
	var n := store.count()
	if n and await UI.ask(self, "Clear deck?", "Remove all %d cards from “%s”? The deck itself stays." % [n, store.current], "Clear", true):
		store.clear()
		note("Deck cleared")


func ask_qty(entry: Dictionary) -> void:
	var v := await UI.prompt(self, "Copies", "How many copies?", str(entry["qty"]), "Set")
	if v.is_valid_int():
		store.set_qty(entry, int(v))


# ------------------------------------------------------------------ deck from the clipboard
func paste_deck() -> void:
	var wants := DeckList.parse(DisplayServer.clipboard_get())
	if wants.is_empty():
		note("The clipboard has no deck list. Copy one from MOXGATE or Moxfield first.", "Error", 6)
		return
	var mode := "replace"
	if not store.deck.is_empty():
		var n := 0
		for w in wants:
			n += w.qty
		var pick := await UI.choose(self, "Load deck", "The clipboard has %d cards. “%s” already has %d cards. Replace it, add to it, or keep it and start a new deck?"
			% [n, store.current, store.count()], ["Cancel", "Add to this deck", "New deck", "Replace this deck"])
		match pick:
			"Add to this deck": mode = "add"
			"Replace this deck": mode = "replace"
			"New deck": mode = "new"
			_: return
	note("Looking up %d cards…" % wants.size(), "Muted", 0)
	var res: Dictionary = await DeckList.resolve(wants)
	var found: Array = res["found"]
	if found.is_empty():
		note(res["error"] if res["error"] else "None of those cards were found on Scryfall.", "Error", 8)
		return
	if mode == "new":
		var deck_name := "Imported deck"
		for pair in found:
			if pair[0].commander:
				deck_name = pair[0].name
				break
		store.new_deck(deck_name)
	elif mode == "replace":
		store.deck.clear()
	store.add_many(found)
	var missing: Array = res["missing"]
	if missing:
		var names := ", ".join(missing.slice(0, 3).map(func(w): return w.name))
		note("Not found: " + names + ("…" if missing.size() > 3 else ""), "Error", 10)
	else:
		note("Loaded %d cards" % store.count(), "Muted", 6)
	if not store.deck.is_empty() and selected.is_empty():
		select_card(store.deck[0]["card"], false)


# ------------------------------------------------------------------ print sheets
func open_print() -> void:
	for c in get_children():
		if c is PrintWindow:
			c.queue_free()             # the button toggles the window
			return
	if store.deck.is_empty():
		note("The deck is empty: double-click cards to add them", "Error")
		return
	var items := []
	for e in store.deck:
		var preview := []
		for f in Scryfall.faces(e["card"]):
			preview.append(_preview_url(f))
		items.append({"title": e["card"]["name"], "key": e["card"]["id"], "copies": e["qty"], "faces": preview, "selected": true})
	var win := PrintWindow.new(items, Settings.get_value("print", {}))
	win.make.connect(make_pdf)
	add_child(win)
	win.popup_centered()


## The best image of this face already on disk, else the normal one (shown as a blank until fetched).
static func _preview_url(face: Dictionary) -> String:
	for img_size in ["png", "large", "normal", "small"]:
		var u := Scryfall.image_url(face, img_size)
		if u and Scryfall.cached_path(u):
			return u
	return Scryfall.image_url(face, "normal")


## The image to print: png (745x1040, ~300 dpi at card img_size), or the large JPEG when `small`.
static func _print_url(face: Dictionary, small: bool) -> String:
	for img_size in (["large", "normal"] if small else ["png", "large", "normal"]):
		var u := Scryfall.image_url(face, img_size)
		if u:
			return u
	return ""


func make_pdf(items: Array, sheet: Dictionary) -> void:
	Settings.put("print", sheet)
	var docs := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.use_native_dialog = true
	dlg.title = "Save print sheets"
	dlg.filters = PackedStringArray(["*.pdf ; PDF"])
	dlg.current_dir = docs if DirAccess.dir_exists_absolute(docs) else OS.get_environment("HOME")
	dlg.current_file = (store.current + "-sheets.pdf").replace("/", "-")
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 560))
	var path: String = await _await_file(dlg)
	dlg.queue_free()
	if path.is_empty():
		return
	if not path.to_lower().ends_with(".pdf"):
		path += ".pdf"

	var by_id := {}
	for e in store.deck:
		by_id[e["card"]["id"]] = e["card"]
	var urls := []                 # one per printed face, in order
	for it in items:
		var card: Dictionary = by_id.get(it["key"], {})
		if card.is_empty():
			continue
		for _i in it["copies"]:
			for f in Scryfall.faces(card):
				urls.append(_print_url(f, sheet["small_file"]))
	var unique := {}
	for u in urls:
		if u:
			unique[u] = ""
	var done := 0
	for u in unique:
		done += 1
		note("Fetching images %d of %d…" % [done, unique.size()], "Muted", 0)
		unique[u] = await Scryfall.fetch(u, true)
	var files := []
	for u in urls:
		if unique.get(u, ""):
			files.append(ProjectSettings.globalize_path(unique[u]))
	if files.is_empty():
		note("No card images could be downloaded.", "Error", 8)
		return

	note("Writing PDF…", "Muted", 0)
	var layout := SheetLayout.new(sheet)
	var result := [""]
	var thread := Thread.new()
	thread.start(func(): result[0] = PdfWriter.write(path, layout, files, "Card sheets", CREDIT))
	while thread.is_alive():
		await get_tree().process_frame
	thread.wait_to_finish()
	if result[0]:
		note(result[0], "Error", 8)
	else:
		var sheets := layout.sheets_for(files.size())
		note("Saved %s: %d cards on %d sheet%s" % [path.get_file(), files.size(), sheets, "" if sheets == 1 else "s"], "Muted", 8)


func _await_file(dlg: FileDialog) -> String:
	var picked := [""]
	var finished := [false]
	dlg.file_selected.connect(func(p):
		picked[0] = p
		finished[0] = true)
	dlg.canceled.connect(func(): finished[0] = true)
	while not finished[0] and is_instance_valid(dlg):
		await get_tree().process_frame
		if not dlg.visible and not finished[0]:
			await get_tree().process_frame   # give the native dialog's signal a frame to arrive
			finished[0] = finished[0] or not dlg.visible
	return picked[0]



# ------------------------------------------------------------------ shell
func toggle_deck() -> void:
	sidebar.visible = not sidebar.visible
	splitter.visible = sidebar.visible
	Settings.put("deck_hidden", not sidebar.visible)
	Sfx.play("swoosh", 1.2 if sidebar.visible else 0.9)
	_update_toggle_tips()


func toggle_details() -> void:
	detail.visible = not detail.visible
	Settings.put("details_hidden", not detail.visible)
	Sfx.play("swoosh", 1.2 if detail.visible else 0.9)
	_update_toggle_tips()


func _update_toggle_tips() -> void:
	deck_btn.tooltip_text = "Hide deck (Ctrl+B)" if sidebar.visible else "Show deck (Ctrl+B)"
	details_btn.tooltip_text = "Hide inspect (Ctrl+I)" if detail.visible else "Show inspect (Ctrl+I)"
	var names := Style.PALETTES.keys()
	palette_btn.text = Style.palette.to_upper()
	palette_btn.tooltip_text = "Colour palette: %s. Click for %s (Ctrl+K)" % [Style.palette, names[(names.find(Style.palette) + 1) % names.size()]]
	sound_btn.tooltip_text = "Sound on" if Sfx.enabled else "Sound off"


func _drag_sidebar(x: float) -> void:
	sidebar.custom_minimum_size.x = clampf(x - sidebar.global_position.x, SIDEBAR_MIN, SIDEBAR_MAX)


func cycle_palette() -> void:
	var palette_name := Style.cycle_palette()
	Sfx.play("swoosh", 1.3)
	note("PALETTE → " + palette_name)
	_update_toggle_tips()
	detail.render()


func toggle_sound() -> void:
	var on := Sfx.toggle()
	sound_btn.icon = Style.icon("volume-2" if on else "volume-x")
	Sfx.play("click")
	_update_toggle_tips()


func zoom(step: int) -> void:
	var px := Style.zoom(step)
	var limit := " (largest)" if px == Style.FONT_MAX else " (smallest)" if px == Style.FONT_MIN else ""
	note("Text px %d%s  ·  Ctrl+0 resets to %d" % [px, limit, Style.FONT_SIZE])
	detail.render()


## `godot --path . -- --screenshot [--query "t:dragon"] [--print] [--select]`: save screenshots and quit.
func _screenshot() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--query")
	if i >= 0 and i + 1 < args.size():
		search.text = args[i + 1]
		run_search(args[i + 1])
	if args.has("--print"):
		open_print()
	await get_tree().create_timer(7.0).timeout
	if args.has("--cycle"):          # time palette switches with a full grid on screen
		for n in 3:
			var t0 := Time.get_ticks_usec()
			cycle_palette()
			await get_tree().process_frame
			print("palette -> %s: %.1f ms" % [Style.palette, (Time.get_ticks_usec() - t0) / 1000.0])
	var out := "user://screenshot.png"
	get_viewport().get_texture().get_image().save_png(out)
	print("screenshot: ", ProjectSettings.globalize_path(out))
	for c in get_children():
		if c is PrintWindow:
			c.get_texture().get_image().save_png("user://screenshot-print.png")
			print("screenshot: ", ProjectSettings.globalize_path("user://screenshot-print.png"))
	get_tree().quit()
