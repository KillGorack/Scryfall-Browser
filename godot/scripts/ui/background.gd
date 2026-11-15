class_name Background
extends ColorRect
## The scene behind the glass: one of Style.BACKGROUNDS. Time and the beat come from the shader globals that
## Style drives, so this node only swaps shaders and feeds palette colours.

const SHADERS := {
	"Grid": "res://shaders/bg_grid.gdshader",
	"Tunnel": "res://shaders/bg_tunnel.gdshader",
	"Chrome": "res://shaders/bg_chrome.gdshader",
	"Void": "res://shaders/bg_void.gdshader",
}

var _mat := ShaderMaterial.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = _mat
	Style.changed.connect(_apply)
	resized.connect(_aspect)
	_apply()


func _apply() -> void:
	color = Style.c("sky_top")
	var path: String = "res://shaders/bg_plain.gdshader" if Style.calm() else SHADERS.get(Style.background, SHADERS["Grid"])
	if _mat.shader == null or _mat.shader.resource_path != path:
		_mat.shader = load(path)
	for k in ["sky_top", "sky_mid", "horizon", "sun_top", "sun_bottom"]:
		_mat.set_shader_parameter(k, Style.c(k))
	_mat.set_shader_parameter("grid_color", Style.c("grid"))
	_aspect()


func _aspect() -> void:
	if size.y > 0:
		_mat.set_shader_parameter("aspect", Vector2(size.x / size.y, 1.0))


## Keep redrawing while animating (the shader reads globals, which do not mark the item dirty on their own).
func _process(_d: float) -> void:
	if Style.animating():
		queue_redraw()
