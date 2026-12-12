class_name MenuBackdrop
extends Control
## The scene behind the main menu: the climb, at dusk, going on forever.
##
## It draws the game's own sprite sheets directly instead of loading the
## world. There is no simulation here - a distance that goes up with time, and
## everything placed from it - so the menu still appears instantly.

const CLIMB_SPEED := 0.55
const ANGLE := deg_to_rad(16.0)
const SOIL := Color("#20242b")
const SOIL_DEEP := Color("#14161b")
const TURF := Color("#3d4450")
const STONE_TINT := Color("#4b4f5a")
const PLANT_TINT := Color("#3c4a3f")
const ROCK_TINT := Color("#6d625a")
const FIGURE_TINT := Color("#8f7fb0")

var _distance: float = 0.0
var _sky: SkyView


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sky = SkyView.new()
	_sky.show_behind_parent = true
	_sky.set_palette(
		Color("#171c2e"), Color("#59475a"), Color("#2c3042"), Color("#3f3d52")
	)
	_sky.cloud_colour = Color(0.62, 0.52, 0.62, 0.30)
	add_child(_sky)


func _process(delta: float) -> void:
	_distance += delta * CLIMB_SPEED
	_sky.view_size = size
	_sky.camera_at = Vector2(_distance * 60.0, 0.0)
	_sky.queue_redraw()
	queue_redraw()


func _draw() -> void:
	var upright := size.y > size.x
	# Upright, the scene takes the top of the screen and the buttons take the
	# bottom. In landscape the buttons are on the left, so it moves right.
	var anchor := size * (Vector2(0.56, 0.43) if upright else Vector2(0.72, 0.66))
	var metre := minf(size.x, size.y) / (6.6 if upright else 9.0)
	var far := size.length() / metre

	# From here x runs up the hill and y points out of it, in metres.
	draw_set_transform(anchor, -ANGLE, Vector2(metre, metre))
	draw_rect(Rect2(-far, 0.0, far * 2.0, far), SOIL)
	draw_rect(Rect2(-far, 1.7, far * 2.0, far), SOIL_DEEP)

	_scatter(
		far, 2.6, 71, TerrainView.STONE_SHEET, TerrainView.STONE_TILE,
		SpriteTint.for_colour(
			STONE_TINT, TerrainView.STONE_MEAN, TerrainView.STONE_PEAK),
		0.6, 1.4
	)
	draw_rect(Rect2(-far, -0.03, far * 2.0, 0.06), TURF)
	_scatter(
		far, 1.1, 29, TerrainView.PLANT_SHEET, TerrainView.PLANT_TILE,
		SpriteTint.for_colour(
			PLANT_TINT, TerrainView.PLANT_MEAN, TerrainView.PLANT_PEAK),
		0.35, 0.65
	)

	var radius := Climber.SPRITE_ROCK_RADIUS
	var half := radius * Boulder2D.SPRITE_SPAN
	var roll := wrapi(
		roundi(_distance / radius / TAU * Boulder2D.SHEET_FRAMES),
		0, Boulder2D.SHEET_FRAMES
	)
	draw_texture_rect_region(
		Boulder2D.ROLL_SHEET, Rect2(-half, -radius - half, half * 2.0, half * 2.0),
		_tile(roll, Boulder2D.SHEET_COLUMNS, Vector2.ONE * Boulder2D.SHEET_TILE),
		SpriteTint.for_colour(
			ROCK_TINT, Boulder2D.SHEET_MEAN, Boulder2D.SHEET_PEAK)
	)

	var step := wrapi(
		roundi(_distance * 2.4 / TAU * Climber.CYCLE_FRAMES),
		0, Climber.CYCLE_FRAMES
	)
	var feet := -radius - Climber.SPRITE_BACK_OFF
	draw_texture_rect_region(
		Climber.SHEET,
		Rect2(Vector2(feet - Climber.SHEET_ORIGIN_X, -Climber.SHEET_METRES.y),
			Climber.SHEET_METRES),
		_tile(step, Climber.SHEET_COLUMNS, Climber.SHEET_TILE),
		SpriteTint.for_colour(
			FIGURE_TINT, Climber.SHEET_MEAN, Climber.SHEET_PEAK)
	)
	draw_set_transform(Vector2.ZERO)


## A row of props standing on the hill, sliding past as the climb goes on.
func _scatter(
	far: float, spacing: float, salt: int, sheet: Texture2D, tile: Vector2,
	tint: Color, smallest: float, largest: float
) -> void:
	var rng := RandomNumberGenerator.new()
	for i in range(
		floori((_distance - far) / spacing), ceili((_distance + far) / spacing)
	):
		# From the prop's own index, so each keeps its look as it passes.
		rng.seed = hash(Vector2i(i, salt))
		if rng.randf() < 0.3:
			continue
		var width := rng.randf_range(smallest, largest)
		var tall := width * tile.y / tile.x
		var x := i * spacing + rng.randf_range(-0.35, 0.35) * spacing - _distance
		draw_texture_rect_region(
			sheet, Rect2(x - width * 0.5, -tall, width, tall),
			_tile(rng.randi() % 8, 4, tile), tint
		)


static func _tile(index: int, columns: int, tile: Vector2) -> Rect2:
	return Rect2(Vector2(index % columns, index / columns) * tile, tile)
