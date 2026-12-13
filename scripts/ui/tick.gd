class_name Tick
extends Control
## A small round box, ticked or not. The game's font has no tick in it.

var done: bool = false
var colour := Color(0.56, 0.80, 0.46)


static func make(is_done: bool, size_: float = 18.0) -> Tick:
	var tick := Tick.new()
	tick.done = is_done
	tick.custom_minimum_size = Vector2(size_, size_)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tick


func _draw() -> void:
	var middle := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 1.0
	if not done:
		draw_arc(middle, radius, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.22), 1.5, true)
		return
	draw_circle(middle, radius, colour)
	draw_polyline(PackedVector2Array([
		middle + Vector2(-0.48, 0.02) * radius, middle + Vector2(-0.12, 0.38) * radius,
		middle + Vector2(0.50, -0.34) * radius,
	]), Color(0.07, 0.10, 0.07), radius * 0.28, true)
