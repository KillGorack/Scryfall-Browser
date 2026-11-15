class_name UI
extends RefCounted
## Small widget factory + awaitable dialogs. Looks come from Style's theme variations, never from here.


static func label(text := "", variation := "", wraps := false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if wraps:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 40
	return l


static func icon_button(icon_name: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.theme_type_variation = "Flat"
	b.icon = Style.icon(icon_name)
	b.expand_icon = false
	b.custom_minimum_size = Vector2(32, 32)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): Sfx.play("click", 1.4))
	b.pressed.connect(on_press)
	return b


## Outlined neon button. Text is shown in capitals (the Orbitron look).
static func button(text: String, on_press: Callable, variation := "Neon") -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.theme_type_variation = variation
	b.custom_minimum_size = Vector2(80, 32)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): Sfx.play("click"))
	b.pressed.connect(on_press)
	return b


## "// TITLE" in the neon section font.
static func section(title: String) -> Label:
	return label("// " + title.to_upper(), "Section")


static func link(text: String, on_press: Callable, quiet := false) -> LinkButton:
	var l := LinkButton.new()
	l.text = text
	l.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	l.focus_mode = Control.FOCUS_NONE
	if quiet:
		l.theme_type_variation = "QuietLink"
	l.pressed.connect(on_press)
	return l


static func surface(padding := Vector2(16, 14), react := false) -> GlassPanel:
	return GlassPanel.new(padding, react)


static func margin(child: Control, h := 14, v := 10) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, h)
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, v)
	m.add_child(child)
	return m


static func hbox(sep := 6) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func vbox(sep := 6) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func select(values: Array, current: String) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.fit_to_longest_item = false
	o.clip_text = true
	set_options(o, values, current)
	return o


static func set_options(o: OptionButton, values: Array, current: String) -> void:
	o.clear()
	for v in values:
		o.add_item(str(v))
	var i := values.find(current)
	o.select(maxi(i, 0))


static func selected_text(o: OptionButton) -> String:
	return o.get_item_text(o.selected) if o.selected >= 0 else ""


# ------------------------------------------------------------------ dialogs (await them)
class _Waiter:
	signal done(value: String)
	var fired := false

	func fire(v: String) -> void:
		if not fired:
			fired = true
			done.emit(v)


## Message with buttons; the last one is the main action (red if `danger`). Returns its text, or "" if closed.
static func choose(owner: Node, title: String, message: String, buttons: Array, danger := false) -> String:
	var dlg := AcceptDialog.new()
	dlg.title = title
	dlg.dialog_text = message
	dlg.dialog_autowrap = true
	dlg.min_size = Vector2i(400, 0)
	dlg.get_ok_button().text = buttons.back()
	if danger:
		dlg.get_ok_button().theme_type_variation = "Danger"
	for b in buttons.slice(0, buttons.size() - 1):
		dlg.add_button(b, false, b)
	var w := _Waiter.new()
	dlg.confirmed.connect(w.fire.bind(buttons.back()))
	dlg.custom_action.connect(func(a): w.fire(a))
	dlg.canceled.connect(w.fire.bind(""))
	owner.add_child(dlg)
	dlg.popup_centered()
	var v: String = await w.done
	dlg.queue_free()
	return v


static func ask(owner: Node, title: String, message: String, ok: String, danger := false) -> bool:
	return await choose(owner, title, message, ["Cancel", ok], danger) == ok


## One line of text. Returns it stripped, or "" if cancelled.
static func prompt(owner: Node, title: String, field: String, value := "", ok := "Save") -> String:
	var dlg := AcceptDialog.new()
	dlg.title = title
	dlg.min_size = Vector2i(360, 0)
	dlg.get_ok_button().text = ok
	dlg.add_cancel_button("Cancel")
	var box := vbox(4)
	box.add_child(label(field, "Muted"))
	var line := LineEdit.new()
	line.text = value
	line.select_all_on_focus = true
	box.add_child(line)
	dlg.add_child(box)
	dlg.register_text_enter(line)
	var w := _Waiter.new()
	dlg.confirmed.connect(func(): w.fire(line.text.strip_edges()))
	dlg.canceled.connect(w.fire.bind(""))
	owner.add_child(dlg)
	dlg.popup_centered()
	line.grab_focus.call_deferred()
	var v: String = await w.done
	dlg.queue_free()
	return v
