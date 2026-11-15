class_name Shine
extends RefCounted
## Card images on screen (shaders/card_shine.gdshader): rounded corners always, and the foil shine while the
## mouse is over the card (if Style.shine is on).

const SHADER := preload("res://shaders/card_shine.gdshader")


## `image` gets the material; `hover` is the control whose mouse events drive the shine (the cell, or the image).
static func attach(image: CanvasItem, hover: Control) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	image.material = mat
	var state := {"tween": null}
	hover.mouse_entered.connect(func():
		if Style.shine:
			_fade(image, mat, state, 1.0))
	hover.mouse_exited.connect(func(): _fade(image, mat, state, 0.0))
	hover.gui_input.connect(func(e):
		if e is InputEventMouseMotion and image is Control:
			var local: Vector2 = (image as Control).get_local_mouse_position() / (image as Control).size
			mat.set_shader_parameter("mouse", local))


static func _fade(image: CanvasItem, mat: ShaderMaterial, state: Dictionary, to: float) -> void:
	if state["tween"]:
		state["tween"].kill()
	var from: Variant = mat.get_shader_parameter("strength")
	var tw := image.create_tween()
	tw.tween_method(func(v): mat.set_shader_parameter("strength", v), float(from) if from != null else 0.0, to, 0.18)
	state["tween"] = tw
