class_name Splitter
extends Control
## Thin vertical handle in the gutter between two panels; drag it to resize the panel on its left.
## Invisible until the pointer is over it.

signal dragged(global_x: float)
signal released

var _hover := false
var _dragging := false


func _ready() -> void:
	custom_minimum_size.x = Style.GUTTER
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	mouse_entered.connect(func():
		_hover = true
		queue_redraw())
	mouse_exited.connect(func():
		_hover = false
		queue_redraw())


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if not event.pressed:
			released.emit()
	elif event is InputEventMouseMotion and _dragging:
		dragged.emit(get_global_mouse_position().x - Style.GUTTER / 2.0)


func _draw() -> void:
	if _hover or _dragging:
		draw_rect(Rect2(Vector2(size.x / 2 - 1, 0), Vector2(2, size.y)), Style.glow("neon_a", 1.8))
