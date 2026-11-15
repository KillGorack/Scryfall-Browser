class_name GlassPanel
extends Container
## A frosted-glass panel (shaders/glass.gdshader). Lays its children out inside `pad`, like a PanelContainer.
## The glass is drawn by an internal ColorRect that is `MARGIN` bigger on every side, so the glow can spill out.
## `react` = brighten the border on hover; call `set_focus_glow(true)` to light it up (e.g. a focused search box).

const SHADER := preload("res://shaders/glass.gdshader")
const MARGIN := 48.0

var pad := Vector2(16, 14)
var react := false
var glow := 1.0
var radius := 14.0

var _back := ColorRect.new()
var _mat := ShaderMaterial.new()
var _hover := 0.0
var _focus := false
var _tween: Tween


func _init(padding := Vector2(16, 14), hover_react := false) -> void:
	pad = padding
	react = hover_react
	mouse_filter = Control.MOUSE_FILTER_PASS


func _ready() -> void:
	_mat.shader = SHADER
	_mat.set_shader_parameter("seed", randf() * TAU)
	_mat.set_shader_parameter("margin", MARGIN)
	_mat.set_shader_parameter("radius", radius)
	_mat.set_shader_parameter("glow", glow)
	_back.material = _mat
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_back, false, Node.INTERNAL_MODE_FRONT)
	Style.changed.connect(_apply_tint)
	_apply_tint()
	if react:
		mouse_entered.connect(func(): _to_hover(1.0))
		mouse_exited.connect(func(): _to_hover(1.0 if _focus else 0.0))


func _apply_tint() -> void:
	_mat.set_shader_parameter("tint", Style.c("glass"))


func set_focus_glow(on: bool) -> void:
	_focus = on
	_to_hover(1.0 if on else 0.0)


func _to_hover(v: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(func(x):
		_hover = x
		_mat.set_shader_parameter("hover", x), _hover, v, 0.25)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_back.position = -Vector2(MARGIN, MARGIN)
		_back.size = size + Vector2(MARGIN, MARGIN) * 2
		_mat.set_shader_parameter("box_size", size)
		for c in get_children():
			if c is Control and c.visible:
				fit_child_in_rect(c, Rect2(pad, size - pad * 2))


func _get_minimum_size() -> Vector2:
	var m := Vector2.ZERO
	for c in get_children():
		if c is Control and c.visible:
			m = m.max(c.get_combined_minimum_size())
	return m + pad * 2
