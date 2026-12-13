class_name MenuBackdrop
extends Control
## The scene behind the main menu: the climb, at dusk, going on forever.
##
## It draws the game's own sprite sheets directly instead of loading the
## world. There is no simulation here - a distance that goes up with time, and
## everything placed from it - so the menu still appears instantly.

const CLIMB_SPEED := 0.55
const ANGLE := deg_to_rad(16.0)
const SOIL := Color("#4a3a3c")
const SOIL_DEEP := Color("#15151b")
const TURF := Color("#59654a")
const STONE_TINT := Color("#4b4f5a")
const PLANT_TINT := Color("#566548")
const ROCK_TINT := Color("#6d625a")

var _distance: float = 0.0
var _sky: SkyView
var _earth: Node2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sky = SkyView.new()
	_sky.show_behind_parent = true
	_sky.set_palette(
		Color("#1d2444"), Color("#b4705f"), Color("#3a3a58"), Color("#6b5068")
	)
	_sky.cloud_colour = Color(0.80, 0.58, 0.58, 0.55)
	# Going down behind the mountains.
	_sky.sun_at = Vector2(0.56, 0.36)
	_sky.sun_at_upright = Vector2(0.24, 0.17)
	_sky.sun = 0.9
	_sky.sun_colour = Color("#ffc98a")
	_sky.woods = Color("#2b3040")
	add_child(_sky)
	# The earth repeats, and nothing else here may.
	_earth = Node2D.new()
	_earth.show_behind_parent = true
	_earth.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_earth.draw.connect(_draw_earth)
	add_child(_earth)


func _process(delta: float) -> void:
	_distance += delta * CLIMB_SPEED
	_sky.view_size = size
	_sky.camera_at = Vector2(_distance * 60.0, 0.0)
	_sky.queue_redraw()
	_earth.queue_redraw()
	queue_redraw()


## Where the hill is: from here x runs up it and y points into it, in metres.
## `along` is how many metres up the hill to put the origin.
func _stand(on: CanvasItem, along: float = 0.0) -> float:
	var upright := size.y > size.x
	# Upright, the scene takes the top of the screen and the buttons take the
	# bottom. In landscape the buttons are on the left, so it moves right.
	var anchor := size * (Vector2(0.56, 0.43) if upright else Vector2(0.72, 0.66))
	var metre := minf(size.x, size.y) / (6.6 if upright else 9.0)
	var far := size.length() / metre

	on.draw_set_transform(
		anchor + Vector2(along * metre, 0.0).rotated(-ANGLE), -ANGLE, Vector2(metre, metre))
	return far


func _draw_earth() -> void:
	var far := _stand(_earth)
	var wall := TerrainView.WALL_METRES
	var here := fposmod(_distance, wall.x)
	var rows := PackedFloat32Array([0.0, 1.5, 5.0, far])
	for r in rows.size() - 1:
		var shades := PackedColorArray()
		for k: int in [r, r, r + 1, r + 1]:
			shades.append(SpriteTint.for_colour(
				SOIL.lerp(SOIL_DEEP, minf(k * 0.5, 1.0)),
				TerrainView.SOIL_MEAN, TerrainView.SOIL_PEAK
			))
		_earth.draw_polygon(
			PackedVector2Array([
				Vector2(-far, rows[r]), Vector2(far, rows[r]),
				Vector2(far, rows[r + 1]), Vector2(-far, rows[r + 1]),
			]), shades,
			PackedVector2Array([
				Vector2(here - far, rows[r]) / wall, Vector2(here + far, rows[r]) / wall,
				Vector2(here + far, rows[r + 1]) / wall,
				Vector2(here - far, rows[r + 1]) / wall,
			]), TerrainView.SOIL
		)
	# Turf, ragged underneath, sliding past with everything else.
	var top := SpriteTint.for_colour(TURF, TerrainView.SOIL_MEAN, TerrainView.SOIL_PEAK)
	var step := TerrainView.COVER_STEP
	for i in range(floori((_distance - far) / step), ceili((_distance + far) / step)):
		var x := i * step - _distance
		var a := _ragged(i)
		var b := _ragged(i + 1)
		_earth.draw_polygon(
			PackedVector2Array([
				Vector2(x, 0.0), Vector2(x + step, 0.0),
				Vector2(x + step, b), Vector2(x, a),
			]), PackedColorArray([top, top, top.darkened(0.25), top.darkened(0.25)]),
			PackedVector2Array([
				Vector2(i * step, 0.0) / 6.0, Vector2((i + 1) * step, 0.0) / 6.0,
				Vector2((i + 1) * step, b * 2.0) / 6.0, Vector2(i * step, a * 2.0) / 6.0,
			]), TerrainView.SOIL
		)


static func _ragged(i: int) -> float:
	return 0.20 + 0.18 * fposmod(sin(i * 12.9898) * 43758.5453, 1.0)


func _draw() -> void:
	var far := _stand(self)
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

	var feet := -radius - Climber.SPRITE_BACK_OFF
	_stand(self, feet)
	Outfit.paint(self, 1.0, Climber.CYCLE_PUSH, _distance * 2.4, _distance * 7.0, 0.30)
	draw_set_transform(Vector2.ZERO)

	# In landscape the words are over the scene rather than under it.
	if size.x >= size.y:
		var dark := Color(0.05, 0.05, 0.09, 0.62)
		var clear := Color(dark, 0.0)
		draw_polygon(
			PackedVector2Array([
				Vector2.ZERO, Vector2(size.x * 0.52, 0.0),
				Vector2(size.x * 0.52, size.y), Vector2(0.0, size.y),
			]), PackedColorArray([dark, clear, clear, dark])
		)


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
		var index := rng.randi() % 8
		draw_texture_rect_region(
			sheet, Rect2(x - width * 0.5, -tall, width, tall),
			SpriteTint.tile_rect(index % 4, index / 4, tile), tint
		)


static func _tile(index: int, columns: int, tile: Vector2) -> Rect2:
	return Rect2(Vector2(index % columns, index / columns) * tile, tile)
