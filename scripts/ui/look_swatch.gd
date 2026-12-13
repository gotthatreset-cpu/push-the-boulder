class_name LookSwatch
extends Button
## What one thing on the Looks page looks like, small: the hat itself, or the
## colour of an outfit, a cape, a glove or a trail. Pressing it tries it on.

var item: Dictionary = {}
var owned: bool = false


static func make(new_item: Dictionary, is_owned: bool, across: float) -> LookSwatch:
	var swatch := LookSwatch.new()
	swatch.item = new_item
	swatch.owned = is_owned
	swatch.flat = true
	swatch.focus_mode = Control.FOCUS_NONE
	swatch.custom_minimum_size = Vector2(across, across)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		swatch.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	return swatch


func _draw() -> void:
	var middle := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 2.0
	var edge := Color(1.0, 1.0, 1.0, 0.75 if owned else 0.30)
	if item.has("picture"):
		var index := int(item["picture"])
		var tile := Outfit.HAT_TILE
		# The middle of the tile: the hats leave the rest of it empty.
		var source := Rect2(
			(index % Outfit.HAT_COLUMNS) * tile + tile * 0.2,
			floorf(index / float(Outfit.HAT_COLUMNS)) * tile + tile * 0.17,
			tile * 0.6, tile * 0.6)
		draw_texture_rect_region(
			Outfit.HATS, Rect2(middle - Vector2.ONE * (radius + 2.0),
				Vector2.ONE * (radius + 2.0) * 2.0), source)
		return
	var hex := String(item.get("colour", item.get("glove", "")))
	if hex.is_empty():
		hex = String(item.get("skin", ""))
	if hex == "rainbow":
		for k in 12:
			var from := TAU * k / 12.0
			draw_colored_polygon(PackedVector2Array([
				middle, middle + Vector2.from_angle(from) * radius,
				middle + Vector2.from_angle(from + TAU / 24.0) * radius,
				middle + Vector2.from_angle(from + TAU / 12.0) * radius,
			]), Color.from_hsv(k / 12.0, 0.55, 1.0))
	elif hex.is_valid_html_color():
		draw_circle(middle, radius, Color(hex))
		if item.has("lining"):
			draw_circle(middle, radius * 0.40, Color(String(item["lining"])))
	else:
		# The one that is nothing at all.
		draw_line(middle + Vector2(-0.5, 0.5) * radius,
			middle + Vector2(0.5, -0.5) * radius, edge, 2.0, true)
	draw_arc(middle, radius, 0.0, TAU, 32, edge, 2.0, true)
