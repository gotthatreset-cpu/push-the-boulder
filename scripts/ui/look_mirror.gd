class_name LookMirror
extends Control
## Him, large, at the top of the Looks page, wearing what he is wearing and
## whatever is being tried on.

## Slot -> item id, over the top of what he really has on.
var trying: Dictionary = {}

var _clock: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func try_on(item: Dictionary) -> void:
	trying = {String(item["slot"]): String(item["id"])}
	queue_redraw()


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


func _draw() -> void:
	# The sky at the bottom of the mountain, and a bit of its grass.
	var top := Color("#3d6da8")
	var low := Color("#a9c6dc")
	draw_polygon(PackedVector2Array([
		Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y),
	]), PackedColorArray([top, top, low, low]))
	var ground := size.y * 0.90
	draw_rect(Rect2(0.0, ground, size.x, size.y - ground), Color("#566b3c"))
	draw_rect(Rect2(0.0, ground, size.x, 3.0), Color("#86a05c"))

	var ppm := size.y * 0.43
	var foot := Vector2(size.x * 0.5 - 0.2 * ppm, ground + 2.0)
	var radius := Climber.SPRITE_ROCK_RADIUS
	var stride := _clock * 2.2
	var gap := radius + Climber.SPRITE_BACK_OFF
	var half := radius * Boulder2D.SPRITE_SPAN * ppm
	var frame := wrapi(
		roundi(stride / 2.4 / radius / TAU * Boulder2D.SHEET_FRAMES),
		0, Boulder2D.SHEET_FRAMES)
	draw_texture_rect_region(
		Boulder2D.ROLL_SHEET,
		Rect2(foot + Vector2(gap, -radius) * ppm - Vector2(half, half),
			Vector2(half, half) * 2.0),
		Rect2(Vector2(frame % Boulder2D.SHEET_COLUMNS, frame / Boulder2D.SHEET_COLUMNS)
			* Boulder2D.SHEET_TILE, Vector2.ONE * Boulder2D.SHEET_TILE),
		SpriteTint.for_colour(
			Color("#6d625a"), Boulder2D.SHEET_MEAN, Boulder2D.SHEET_PEAK))

	draw_set_transform(foot)
	Cosmetics.trying = trying
	Outfit.paint(self, ppm, Climber.CYCLE_PUSH, stride, _clock * 6.0, 0.42)
	Cosmetics.trying = {}
	draw_set_transform(Vector2.ZERO)
