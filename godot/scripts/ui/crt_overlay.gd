class_name CrtOverlay
extends ColorRect
## Scanlines + rolling band + edge vignette over the whole window (shaders/crt.gdshader). Never takes input.


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/crt.gdshader")
	material = mat
	Style.changed.connect(func(): visible = Style.crt and not Style.calm())
	visible = Style.crt and not Style.calm()
