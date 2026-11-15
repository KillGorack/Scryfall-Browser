extends Node
## NEON//GRID: the whole look. A palette (Sunset / Acid / Ice), fonts, the generated Theme, and the beat.
##
## Colours above 1.0 bloom: the project renders 2D in HDR with a glow pass (main.gd adds the WorldEnvironment),
## so `glow(token, 2.0)` makes a neon colour that actually lights up.
##
## The beat: a 140 BPM clock (dubstep tempo). `beat` is a kick envelope, 1.0 on the hit decaying to 0, pushed
## to every shader as the global uniform `beat`, alongside `ui_time`. Both stop while the window is unfocused
## or animation is off, so an idle app stops redrawing.
##
## Theme type variations (widgets ask for these, never for colours):
##   Label   Muted Dim Strong Title Heading Section Logo LogoSub Mono MonoNeon Price Error Small SmallLit
##   Button  Neon Flat Armed Chip Row Danger
##   LineEdit Search     PanelContainer Pill Chip CellIdle CellHover CellSelected Tip

signal changed

const GUTTER := 14
const RADIUS := 12
const FONT_SIZE := 14
const FONT_MIN := 10
const FONT_MAX := 24
const BPM := 140.0

const PALETTES := {
	"Sunset": {
		"neon_a": Color("#00f0ff"), "neon_b": Color("#ff2bd6"), "neon_c": Color("#ffb800"),
		"sky_top": Color("#07011a"), "sky_mid": Color("#2a0b52"), "horizon": Color("#ff2a6d"),
		"sun_top": Color("#ffe14d"), "sun_bottom": Color("#ff1f8f"), "grid": Color("#ff2bd6"),
		"glass": Color("#0d0524"), "text": Color("#ece6ff"), "muted": Color("#a99bd6"), "dim": Color("#9486c9"),
		"good": Color("#3dffa8"), "error": Color("#ff4d6d"), "bright": Color(1.15, 1.12, 1.25), "field": Color(0, 0, 0, 0.3),
	},
	"Acid": {
		"neon_a": Color("#b6ff00"), "neon_b": Color("#9d4dff"), "neon_c": Color("#00ffa3"),
		"sky_top": Color("#020805"), "sky_mid": Color("#16083a"), "horizon": Color("#7a2cff"),
		"sun_top": Color("#e8ff5a"), "sun_bottom": Color("#22d36b"), "grid": Color("#b6ff00"),
		"glass": Color("#060d0a"), "text": Color("#eaffe0"), "muted": Color("#9fc59a"), "dim": Color("#86ab88"),
		"good": Color("#b6ff00"), "error": Color("#ff4d6d"), "bright": Color(1.15, 1.12, 1.25), "field": Color(0, 0, 0, 0.3),
	},
	"Ice": {
		"neon_a": Color("#7df9ff"), "neon_b": Color("#4d6bff"), "neon_c": Color("#ffffff"),
		"sky_top": Color("#010614"), "sky_mid": Color("#08234d"), "horizon": Color("#2fb8ff"),
		"sun_top": Color("#ffffff"), "sun_bottom": Color("#57c7ff"), "grid": Color("#7df9ff"),
		"glass": Color("#040b1c"), "text": Color("#e6f6ff"), "muted": Color("#93b4d1"), "dim": Color("#7f9dc0"),
		"good": Color("#7dffcf"), "error": Color("#ff6b8a"), "bright": Color(1.15, 1.12, 1.25), "field": Color(0, 0, 0, 0.3),
	},
	# the calm ones: no bloom, no animated scene, no beat, no scanlines (see calm())
	"Graphite": {
		"neon_a": Color("#8fb3d1"), "neon_b": Color("#6f7f91"), "neon_c": Color("#d4b26a"),
		"sky_top": Color("#17191c"), "sky_mid": Color("#25282d"), "horizon": Color("#25282d"),
		"sun_top": Color("#25282d"), "sun_bottom": Color("#25282d"), "grid": Color("#33373d"),
		"glass": Color("#1c1f23"), "text": Color("#d8dadf"), "muted": Color("#a3a8b0"), "dim": Color("#868c95"),
		"good": Color("#9ccc9c"), "error": Color("#e57f7f"), "bright": Color("#f2f3f5"), "field": Color(0, 0, 0, 0.25),
	},
	"Paper": {
		"neon_a": Color("#2f6690"), "neon_b": Color("#8c7a5e"), "neon_c": Color("#8a5a14"),
		"sky_top": Color("#e9e3d6"), "sky_mid": Color("#d5cdbb"), "horizon": Color("#d5cdbb"),
		"sun_top": Color("#d5cdbb"), "sun_bottom": Color("#d5cdbb"), "grid": Color("#c4bba6"),
		"glass": Color("#f4f0e6"), "text": Color("#2a2620"), "muted": Color("#5e5649"), "dim": Color("#7a7062"),
		"good": Color("#2f6b34"), "error": Color("#a63d2c"), "bright": Color("#15120e"), "field": Color(0, 0, 0, 0.06),
	},
}
const CALM := ["Graphite", "Paper"]
const LIGHT := ["Paper"]
const BACKGROUNDS := ["Grid", "Tunnel", "Chrome", "Void"]      # the calm palettes always use a plain gradient

var palette := "Sunset"
var font_size := FONT_SIZE
var background := "Grid"
var animate := true
var shine := true
var crt := true
var theme := Theme.new()
var beat := 0.0
var time := 0.0
var focused := true

var font_body: Font
var font_semi: Font
var font_italic: Font
var font_head: Font          # Orbitron, wide and bold
var font_logo: Font          # Monoton
var font_mono: Font
var _icons := {}


func _ready() -> void:
	palette = str(Settings.get_value("palette", "Sunset"))
	if not PALETTES.has(palette):
		palette = "Sunset"
	background = str(Settings.get_value("background", "Grid"))
	if background not in BACKGROUNDS:
		background = "Grid"
	font_size = clampi(int(Settings.get_value("font_size", FONT_SIZE)), FONT_MIN, FONT_MAX)
	animate = bool(Settings.get_value("animate", true))
	shine = bool(Settings.get_value("shine", true))
	crt = bool(Settings.get_value("crt", true))
	_load_fonts()
	rebuild()
	get_tree().root.theme = theme
	Engine.max_fps = 60


func _process(delta: float) -> void:
	if not animating():
		return
	time += delta
	var phase := fmod(time * BPM / 60.0, 1.0)
	beat = exp(-phase * 6.0)                       # the kick: instant hit, quick decay
	RenderingServer.global_shader_parameter_set("beat", beat)
	RenderingServer.global_shader_parameter_set("ui_time", time)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		focused = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		focused = true


func animating() -> bool:
	return animate and focused and not calm()


## A plain palette: everything that moves or glows stays off, whatever the effect switches say.
func calm() -> bool:
	return palette in CALM


func is_light() -> bool:
	return palette in LIGHT


## A colour nudged away from the background: lighter on dark palettes, darker on light ones.
func soft(token: String, amount := 0.3) -> Color:
	return c(token).darkened(amount * 0.5) if is_light() else c(token).lightened(amount)


## Emphasis white (HDR on neon palettes, so it blooms a little).
func hi(power := 1.3) -> Color:
	return c("bright") if calm() else Color(power, power * 0.95, power * 1.05)


# ------------------------------------------------------------------ colours
func c(token: String) -> Color:
	return PALETTES[palette][token]


## The colour pushed past 1.0 so it blooms. alpha kept.
func glow(token: String, power := 1.8) -> Color:
	var col := c(token)
	if calm():
		return col
	return Color(col.r * power, col.g * power, col.b * power, col.a)


func fade(token: String, alpha: float) -> Color:
	var col := c(token)
	col.a = alpha
	return col


func cycle_palette() -> String:
	var keys := PALETTES.keys()
	palette = keys[(keys.find(palette) + 1) % keys.size()]
	Settings.put("palette", palette)
	rebuild()
	return palette


func set_background(bg_name: String) -> void:
	background = bg_name
	Settings.put("background", bg_name)
	changed.emit()


func set_flag(key: String, on: bool) -> void:
	set(key, on)
	Settings.put(key, on)
	changed.emit()


func zoom(step: int) -> int:
	font_size = FONT_SIZE if step == 0 else clampi(font_size + step, FONT_MIN, FONT_MAX)
	Settings.put("font_size", font_size)
	rebuild()
	return font_size


func icon(icon_name: String) -> Texture2D:
	if not _icons.has(icon_name):
		_icons[icon_name] = load("res://assets/icons/%s.png" % icon_name)
	return _icons[icon_name]


# ------------------------------------------------------------------ fonts
func _load_fonts() -> void:
	font_body = load("res://assets/fonts/ChakraPetch-Regular.ttf")
	font_semi = load("res://assets/fonts/ChakraPetch-SemiBold.ttf")
	var italic := FontVariation.new()
	italic.base_font = font_body
	italic.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.22, 1), Vector2.ZERO)   # slant
	font_italic = italic
	var head := FontVariation.new()
	head.base_font = load("res://assets/fonts/Orbitron.ttf")
	head.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 700}
	head.spacing_glyph = 1
	font_head = head
	var logo := FontVariation.new()
	logo.base_font = load("res://assets/fonts/Monoton-Regular.ttf")
	logo.spacing_glyph = 2
	font_logo = logo
	font_mono = load("res://assets/fonts/ShareTechMono-Regular.ttf")


func spaced(base: Font, spacing: int) -> FontVariation:
	var f := FontVariation.new()
	f.base_font = base
	f.spacing_glyph = spacing
	return f


# ------------------------------------------------------------------ styleboxes
func box(bg: Color, radius := RADIUS, pad := 0.0, border := Color.TRANSPARENT, border_w := 0, shadow := Color.TRANSPARENT, shadow_size := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	sb.anti_aliasing = true
	if border_w:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	if shadow_size:
		sb.shadow_color = shadow
		sb.shadow_size = shadow_size
	return sb


func _labels(t: Theme) -> void:
	var fs := font_size
	# [name, color, size delta, font, uppercase-ish spacing]
	var rows := [
		["Muted", c("muted"), 0, font_body],
		["Dim", c("dim"), -1, font_body],
		["Strong", c("text"), 0, font_semi],
		["Title", c("bright"), 7, font_semi],
		["Heading", c("text"), 2, font_head],
		["Section", glow("neon_a", 1.6), -3, spaced(font_head, 4)],
		["Logo", c("text") if calm() else glow("neon_b", 2.2), 20, font_logo],
		["LogoSub", glow("neon_a", 1.5), -4, spaced(font_head, 6)],
		["Mono", c("muted"), 0, font_mono],
		["MonoNeon", glow("neon_c", 1.5), 0, font_mono],
		["Big", glow("neon_a", 1.4), 14, font_mono],
		["Price", glow("good", 1.5), 4, font_mono],
		["Error", glow("error", 1.5), 0, font_semi],
		["Small", c("muted"), -2, font_body],
		["SmallLit", c("bright"), -2, font_body],     # same font and size as Small, only brighter: no reflow
		["Flavor", c("muted"), 0, font_italic],
	]
	t.set_color("font_color", "Label", c("text"))
	for r in rows:
		t.set_type_variation(r[0], "Label")
		t.set_color("font_color", r[0], r[1])
		t.set_font("font", r[0], r[3])
		t.set_font_size("font_size", r[0], fs + r[2])
	t.set_color("font_shadow_color", "Logo", fade("neon_b", 0.6))
	t.set_constant("shadow_outline_size", "Logo", 6)


func _buttons(t: Theme) -> void:
	# Neon: outlined, uppercase-feeling Orbitron, glows on hover
	t.set_type_variation("Neon", "Button")
	t.set_stylebox("normal", "Neon", box(fade("neon_a", 0.06), 8, 8, fade("neon_a", 0.55), 1))
	t.set_stylebox("hover", "Neon", box(fade("neon_a", 0.16), 8, 8, glow("neon_a", 1.6), 1, fade("neon_a", 0.35), 10))
	t.set_stylebox("pressed", "Neon", box(fade("neon_b", 0.25), 8, 8, glow("neon_b", 1.8), 1, fade("neon_b", 0.4), 12))
	t.set_stylebox("disabled", "Neon", box(Color(1, 1, 1, 0.03), 8, 8, fade("dim", 0.5), 1))
	t.set_stylebox("focus", "Neon", StyleBoxEmpty.new())
	t.set_font("font", "Neon", spaced(font_head, 2))
	t.set_font_size("font_size", "Neon", font_size - 4)
	t.set_color("font_color", "Neon", soft("neon_a", 0.35))
	t.set_color("font_hover_color", "Neon", glow("neon_a", 1.4))
	t.set_color("font_pressed_color", "Neon", glow("neon_b", 1.4))
	t.set_color("font_focus_color", "Neon", soft("neon_a", 0.35))
	t.set_color("font_disabled_color", "Neon", c("dim"))
	t.set_type_variation("Danger", "Neon")
	t.set_stylebox("normal", "Danger", box(fade("error", 0.06), 8, 8, fade("error", 0.6), 1))
	t.set_stylebox("hover", "Danger", box(fade("error", 0.18), 8, 8, glow("error", 1.6), 1, fade("error", 0.35), 10))
	t.set_color("font_color", "Danger", soft("error", 0.2))
	t.set_color("font_hover_color", "Danger", glow("error", 1.4))

	# Flat: icon only; the icon lights up (blooms) on hover
	t.set_type_variation("Flat", "Button")
	for s in ["normal", "disabled", "focus"]:
		t.set_stylebox(s, "Flat", box(Color.TRANSPARENT, 8, 7))
	t.set_stylebox("hover", "Flat", box(fade("neon_a", 0.10), 8, 7))
	t.set_stylebox("pressed", "Flat", box(fade("neon_b", 0.18), 8, 7))
	t.set_color("icon_normal_color", "Flat", c("muted"))
	t.set_color("icon_focus_color", "Flat", c("muted"))
	t.set_color("icon_hover_color", "Flat", glow("neon_a", 2.2))
	t.set_color("icon_pressed_color", "Flat", glow("neon_b", 2.2))
	t.set_color("icon_hover_pressed_color", "Flat", glow("neon_b", 2.2))
	t.set_color("icon_disabled_color", "Flat", fade("dim", 0.5))
	t.set_constant("icon_max_width", "Flat", 18)
	t.set_type_variation("Armed", "Flat")
	t.set_color("icon_normal_color", "Armed", glow("error", 2.0))
	t.set_color("icon_hover_color", "Armed", glow("error", 2.5))

	t.set_type_variation("Close", "Flat")
	t.set_stylebox("hover", "Close", box(fade("error", 0.16), 8, 7))
	t.set_stylebox("pressed", "Close", box(fade("error", 0.3), 8, 7))
	t.set_color("icon_hover_color", "Close", glow("error", 2.2))
	t.set_color("icon_pressed_color", "Close", glow("error", 2.5))

	# Chip: sort toggles
	t.set_type_variation("Chip", "Button")
	t.set_stylebox("normal", "Chip", box(Color.TRANSPARENT, 20, 0, fade("dim", 0.6), 1))
	t.set_stylebox("hover", "Chip", box(fade("neon_a", 0.08), 20, 0, glow("neon_a", 1.3), 1))
	t.set_stylebox("pressed", "Chip", box(fade("neon_b", 0.28), 20, 0, glow("neon_b", 1.8), 1, fade("neon_b", 0.35), 8))
	t.set_stylebox("hover_pressed", "Chip", box(fade("neon_b", 0.34), 20, 0, glow("neon_b", 2.0), 1, fade("neon_b", 0.4), 10))
	t.set_stylebox("focus", "Chip", StyleBoxEmpty.new())
	for s in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb: StyleBoxFlat = t.get_stylebox(s, "Chip")
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
	t.set_font("font", "Chip", spaced(font_head, 2))
	t.set_font_size("font_size", "Chip", font_size - 5)
	t.set_color("font_color", "Chip", c("muted"))
	t.set_color("font_hover_color", "Chip", c("text"))
	t.set_color("font_pressed_color", "Chip", hi(1.3))
	t.set_color("font_hover_pressed_color", "Chip", hi(1.4))

	# Row: a deck "track"; a neon bar on its left edge on hover
	t.set_type_variation("Row", "Button")
	var row_hover := box(fade("neon_a", 0.08), 6, 0)
	row_hover.border_width_left = 3
	row_hover.border_color = glow("neon_a", 2.0)
	var row_sel := box(fade("neon_b", 0.14), 6, 0)
	row_sel.border_width_left = 3
	row_sel.border_color = glow("neon_b", 2.0)
	t.set_stylebox("normal", "Row", box(Color.TRANSPARENT, 6, 0))
	t.set_stylebox("hover", "Row", row_hover)
	t.set_stylebox("pressed", "Row", row_sel)
	t.set_stylebox("hover_pressed", "Row", row_sel)
	t.set_stylebox("focus", "Row", StyleBoxEmpty.new())

	t.set_stylebox("normal", "Button", t.get_stylebox("normal", "Neon"))
	t.set_stylebox("hover", "Button", t.get_stylebox("hover", "Neon"))
	t.set_stylebox("pressed", "Button", t.get_stylebox("pressed", "Neon"))
	t.set_stylebox("disabled", "Button", t.get_stylebox("disabled", "Neon"))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", c("text"))
	t.set_color("font_hover_color", "Button", glow("neon_a", 1.3))
	t.set_color("icon_normal_color", "Button", c("muted"))
	t.set_color("icon_hover_color", "Button", glow("neon_a", 2.0))
	t.set_color("font_color", "LinkButton", soft("neon_a", 0.2))
	t.set_color("font_hover_color", "LinkButton", glow("neon_a", 1.5))
	t.set_color("font_pressed_color", "LinkButton", glow("neon_b", 1.5))
	t.set_font_size("font_size", "LinkButton", font_size - 1)


func _inputs(t: Theme) -> void:
	t.set_stylebox("normal", "LineEdit", box(c("field"), 8, 8, fade("dim", 0.45), 1))
	t.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, 8, 8, glow("neon_a", 1.6), 1, fade("neon_a", 0.3), 8))
	t.set_stylebox("read_only", "LineEdit", box(Color(0, 0, 0, 0.15), 8, 8))
	t.set_color("font_color", "LineEdit", c("text"))
	t.set_color("font_placeholder_color", "LineEdit", c("dim"))
	t.set_color("caret_color", "LineEdit", glow("neon_a", 2.0))
	t.set_color("selection_color", "LineEdit", fade("neon_b", 0.45))
	t.set_color("clear_button_color", "LineEdit", c("muted"))
	t.set_color("clear_button_color_pressed", "LineEdit", glow("neon_b", 1.6))
	t.set_constant("caret_width", "LineEdit", 2)
	t.set_type_variation("Search", "LineEdit")
	t.set_stylebox("normal", "Search", StyleBoxEmpty.new())
	t.set_stylebox("focus", "Search", StyleBoxEmpty.new())
	t.set_font("font", "Search", font_semi)
	t.set_font_size("font_size", "Search", font_size + 5)
	t.set_constant("caret_width", "Search", 3)

	var opt := box(c("field"), 8, 7, fade("dim", 0.45), 1)
	opt.content_margin_left = 12
	t.set_stylebox("normal", "OptionButton", opt)
	var opt_h := box(fade("neon_a", 0.08), 8, 7, glow("neon_a", 1.4), 1)
	opt_h.content_margin_left = 12
	t.set_stylebox("hover", "OptionButton", opt_h)
	t.set_stylebox("pressed", "OptionButton", opt_h)
	t.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	t.set_color("font_color", "OptionButton", c("text"))
	t.set_color("font_hover_color", "OptionButton", hi(1.2))
	t.set_font("font", "OptionButton", font_semi)

	var popup := box(Color(c("glass"), 0.97), 10, 6, glow("neon_b", 1.2), 1, Color(0, 0, 0, 0.5), 12)
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("panel", "PopupPanel", popup)
	t.set_stylebox("hover", "PopupMenu", box(fade("neon_b", 0.28), 6, 4))
	t.set_color("font_color", "PopupMenu", c("text"))
	t.set_color("font_hover_color", "PopupMenu", hi(1.3))
	t.set_color("font_separator_color", "PopupMenu", c("dim"))
	t.set_stylebox("separator", "PopupMenu", box(fade("dim", 0.4), 0, 0))
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_stylebox("panel", "TooltipPanel", box(Color(c("glass"), 0.96), 8, 8, glow("neon_a", 1.2), 1))
	t.set_color("font_color", "TooltipLabel", c("text"))
	t.set_font("font", "TooltipLabel", font_body)

	t.set_color("font_color", "CheckBox", c("text"))
	t.set_color("font_hover_color", "CheckBox", glow("neon_a", 1.3))
	t.set_color("font_pressed_color", "CheckBox", c("text"))
	t.set_color("icon_normal_color", "CheckBox", c("muted"))
	t.set_color("icon_pressed_color", "CheckBox", glow("neon_a", 1.8))
	t.set_color("icon_hover_color", "CheckBox", glow("neon_a", 1.8))
	t.set_color("icon_hover_pressed_color", "CheckBox", glow("neon_a", 1.8))
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		t.set_stylebox(s, "CheckBox", StyleBoxEmpty.new())

	for bar in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, box(Color(1, 1, 1, 0.03), 3, 3))
		t.set_stylebox("grabber", bar, box(fade("neon_b", 0.45), 3, 3))
		t.set_stylebox("grabber_highlight", bar, box(glow("neon_a", 1.4), 3, 3))
		t.set_stylebox("grabber_pressed", bar, box(glow("neon_b", 1.8), 3, 3))
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_color("default_color", "RichTextLabel", c("text"))
	t.set_font("normal_font", "RichTextLabel", font_body)
	t.set_font("bold_font", "RichTextLabel", font_semi)
	t.set_font("italics_font", "RichTextLabel", font_italic)
	t.set_font("mono_font", "RichTextLabel", font_mono)
	for k in ["normal_font_size", "bold_font_size", "italics_font_size", "mono_font_size"]:
		t.set_font_size(k, "RichTextLabel", font_size)
	t.set_constant("line_separation", "RichTextLabel", 3)
	t.set_stylebox("panel", "AcceptDialog", box(c("glass"), 0, GUTTER))
	t.set_color("color", "HSeparator", fade("dim", 0.4))
	t.set_color("color", "VSeparator", fade("dim", 0.4))


func _panels(t: Theme) -> void:
	t.set_stylebox("panel", "PanelContainer", StyleBoxEmpty.new())
	t.set_type_variation("Pill", "PanelContainer")
	var pill := box(Color(0, 0, 0, 0.35), 8, 0, glow("neon_c", 1.4), 1, fade("neon_c", 0.25), 8)
	pill.content_margin_left = 12
	pill.content_margin_right = 12
	pill.content_margin_top = 2
	pill.content_margin_bottom = 2
	t.set_stylebox("panel", "Pill", pill)
	t.set_type_variation("Chip", "PanelContainer")
	var chip := box(fade("neon_a", 0.07), 10, 0, fade("neon_a", 0.35), 1)
	chip.content_margin_left = 8
	chip.content_margin_right = 8
	chip.content_margin_top = 1
	chip.content_margin_bottom = 1
	t.set_stylebox("panel", "Chip", chip)
	# card cells: nothing at rest, a neon underglow on hover, magenta when selected
	t.set_type_variation("CellIdle", "PanelContainer")
	t.set_stylebox("panel", "CellIdle", box(Color.TRANSPARENT, 14, 8))
	t.set_type_variation("CellHover", "PanelContainer")
	t.set_stylebox("panel", "CellHover", box(fade("neon_a", 0.07), 14, 8, glow("neon_a", 1.5), 1, fade("neon_a", 0.45), 14))
	t.set_type_variation("CellSelected", "PanelContainer")
	t.set_stylebox("panel", "CellSelected", box(fade("neon_b", 0.12), 14, 8, glow("neon_b", 2.0), 2, fade("neon_b", 0.55), 18))


## Builds a fresh Theme and swaps it in once. (Editing the live theme in place fires a change for every
## single setting, and every control re-themes each time: hundreds x thousands = a frozen window.)
func rebuild() -> void:
	var t := Theme.new()
	t.default_font = font_body
	t.default_font_size = font_size
	_labels(t)
	_buttons(t)
	_inputs(t)
	_panels(t)
	theme = t
	if is_inside_tree():
		get_tree().root.theme = t
	for k in ["neon_a", "neon_b", "neon_c"]:
		RenderingServer.global_shader_parameter_set(k, c(k))
	RenderingServer.global_shader_parameter_set("fx", 0.0 if calm() else 1.0)
	if calm():
		beat = 0.0
		RenderingServer.global_shader_parameter_set("beat", 0.0)
	changed.emit()
