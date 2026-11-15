class_name Equalizer
extends Control
## A fake spectrum analyser: bars that dance to the 140 BPM beat. `busy` makes them go wild (loading).

var bars := 20
var busy := false
var _levels := PackedFloat32Array()
var _seeds := PackedFloat32Array()


func _init(bar_count := 20, min_size := Vector2(120, 22)) -> void:
	bars = bar_count
	custom_minimum_size = min_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_levels.resize(bars)
	_seeds.resize(bars)
	for i in bars:
		_seeds[i] = randf() * 10.0


func _process(delta: float) -> void:
	if not (Style.animating() and is_visible_in_tree()):
		return
	var t := Style.time
	for i in bars:
		var x := float(i) / bars
		var bass := Style.beat * (1.0 - x) * 0.9                 # the kick lives in the low bars
		var wob := 0.5 + 0.5 * sin(t * (2.0 + _seeds[i]) + _seeds[i] * 3.0)
		var target := 0.12 + wob * (0.55 if busy else 0.3) + bass
		if busy:
			target += 0.3 * (0.5 + 0.5 * sin(t * 9.0 + i * 0.7))
		_levels[i] = lerpf(_levels[i], clampf(target, 0.05, 1.0), clampf(delta * 14.0, 0.0, 1.0))
	queue_redraw()


func _draw() -> void:
	var w := size.x / bars
	var a := Style.c("neon_a")
	var b := Style.c("neon_b")
	for i in bars:
		var h := maxf(2.0, _levels[i] * size.y)
		var col := a.lerp(b, float(i) / bars)
		var power := 1.0 if Style.calm() else 1.0 + _levels[i] * 1.4
		col = Color(col.r * power, col.g * power, col.b * power)
		draw_rect(Rect2(i * w + 1, size.y - h, maxf(1.0, w - 2), h), col)
