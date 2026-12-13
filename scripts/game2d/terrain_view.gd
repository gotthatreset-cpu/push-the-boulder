class_name TerrainView
extends Node2D
## Draws the hill: ground, surface line, and whatever grows on it.
##
## Geometry lives in Slope; this only draws, which is why Slope can be tested
## without a renderer and why the two never disagree about where the ground
## is - there is exactly one answer and this asks for it.
##
## ONLY A SPAN ROUND THE CAMERA IS DRAWN, and it is drawn again each time the
## camera has moved REDRAW_EVERY metres - well inside the spare at either end.
## The hill is unbounded, so this walks from a little behind the camera to a
## little ahead of it and builds a polygon from the slope's own points. That is the 2D equivalent of the 3D
## build's chunk streaming, and it is far simpler: no chunk cache, no freeing,
## no window - just a loop over the span you can see.

## Metres of hill drawn behind and ahead of the camera centre.
@export var span_behind: float = 26.0
@export var span_ahead: float = 46.0
## How far down the ground polygon extends below the surface, in metres.
@export var ground_depth: float = 30.0
## Metres between sampled surface points. Smaller is smoother and costs more.
@export var sample_step: float = 1.6

var slope: Slope = null
## Where the camera is looking, in metres along the hill.
##
## Moving it is what gets the hill redrawn. Nothing did before: the span was
## built when a zone began and never again, so about 45 m further on the rock
## rolled off the end of the drawn ground into open sky.
var focus_distance: float = 0.0:
	set(value):
		focus_distance = value
		if absf(value - drawn_at) > REDRAW_EVERY:
			refresh()
## The focus the current drawing was built around.
var drawn_at: float = -INF
const REDRAW_EVERY := 4.0

## The earth itself, near the top and far down, and what it is made of.
var ground: Color = Color(0.36, 0.42, 0.26)
var ground_deep: Color = Color(0.21, 0.24, 0.16)
var rocky: bool = false
## The skin on top of it: "grass", "gravel", "snow" or "ice".
var cover: String = "grass"
var cover_colour: Color = Color(0.40, 0.52, 0.24)
## Which pictures on the flora sheet grow here, and how often.
var grows: Array = []
var grow_density: float = 0.0
var surface_line: Color = Color(0.48, 0.56, 0.32)
var tuft: Color = Color(0.43, 0.56, 0.26)
## Set false in zones with nothing growing on them.
var tufted: bool = true
var stone: Color = Color(0.55, 0.53, 0.50)
## How often a rock slot is actually filled. Set per zone: bare rock zones
## want a hillside strewn with it, a meadow wants the occasional one.
var stone_density: float = 0.3
## How often a place for a pine is filled, and what colour its needles are.
var tree_density: float = 0.0
var foliage: Color = Color(0.16, 0.30, 0.20)
## Asked where the mud and ice are. Null draws none.
var hazards: HazardField = null

## Tufts are placed from a fixed seed so they do not crawl as the camera
## moves - the thing that would instantly give away that this is redrawn
## every frame.
const TUFT_SEED := 90210
const TUFT_SPACING := 1.1
const STONE_SEED := 40127
## Wider than the tufts, and NOT a multiple of TUFT_SPACING: a common factor
## would stack every rock on top of a tuft, forever.
##
## 2.6 rather than the 3.7 this started at. The camera shows about 24 metres
## of hill, so 3.7 put four rocks on screen in a zone called Rocky Cliffs,
## which looked like a brown slab somebody had dropped a few pebbles on.
const STONE_SPACING := 2.6

# --- the Blender sheets; see tools/blender/make_scatter.py and docs/ASSETS.md
#
# Both are rendered with the GROUND PLANE ON THE TILE'S BOTTOM EDGE, which is
# why everything below anchors its bottom edge to the surface and nothing
# here has to guess where the soil line is inside the art.
const PLANT_SHEET: Texture2D = preload("res://assets/sprites/scatter_plants.png")
const PLANT_TILE := Vector2(128.0, 128.0)
const PLANT_VARIANTS := 8
const PLANT_COLUMNS := 4
## Metres of world one plant tile covers, from make_scatter.py's KINDS table.
## The tile is square, so this is both its width and its height.
const PLANT_TILE_METRES := 1.0
## Measured by pack_sheet.py. Re-render the sheet and these change.
const PLANT_MEAN := 0.591
const PLANT_PEAK := 0.727

const STONE_SHEET: Texture2D = preload("res://assets/sprites/scatter_rocks.png")
const STONE_TILE := Vector2(256.0, 128.0)
const STONE_VARIANTS := 8
const STONE_COLUMNS := 4
## The rock tile's WIDTH in metres. It is twice as wide as it is tall, so the
## height follows from the tile's own aspect and is not a second constant to
## get out of step.
const STONE_TILE_METRES := 1.9
const STONE_MEAN := 0.639
const STONE_PEAK := 0.729

# --- tools/blender/make_scenery.py
const TREE_SEED := 77003
const TREE_SPACING := 2.3
const TREE_SHEET: Texture2D = preload("res://assets/sprites/trees.png")
const TREE_TILE := Vector2(128.0, 256.0)
const TREE_MEAN := 0.593
const TREE_PEAK := 0.732

# --- tools/blender/make_ground.py. Each tiles, and covers this many metres.
const SOIL: Texture2D = preload("res://assets/sprites/ground_soil.png")
const SOIL_MEAN := 0.531
const SOIL_PEAK := 0.80
const ROCK: Texture2D = preload("res://assets/sprites/ground_rock.png")
const ROCK_MEAN := 0.554
const ROCK_PEAK := 0.80
const WALL_METRES := Vector2(12.0, 6.0)
## How deep each row of the wall lies, and how far it has darkened by then.
const WALL_ROWS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(1.2, 0.10), Vector2(3.5, 0.50),
	Vector2(6.5, 1.0), Vector2(30.0, 1.0),
]
const COVER_STEP := 0.22

# --- tools/blender/make_props.py -- flora. In colour, so it is not tinted.
const FLORA_SHEET: Texture2D = preload("res://assets/sprites/flora.png")
const FLORA_TILE := Vector2(192.0, 192.0)
const FLORA_METRES := 1.2
const FLORA_COUNT := 11
const FLORA_SEED := 51511
const FLORA_SPACING := 1.7

const PATCH_TILE := Vector2(256.0, 64.0)
const MUD_SHEET: Texture2D = preload("res://assets/sprites/mud.png")
const MUD_MEAN := 0.606
const MUD_PEAK := 0.711
const MUD_COLOUR := Color(0.27, 0.19, 0.12)
const ICE_SHEET: Texture2D = preload("res://assets/sprites/ice.png")
const ICE_MEAN := 0.701
const ICE_PEAK := 0.809
## Deep, because it lies in white snow and he has to see it coming.
const ICE_COLOUR := Color(0.26, 0.66, 0.90)
## The crystals on the flora sheet. They stand at both ends of every stretch of
## ice and nowhere else, so they always mean it.
const ICE_MARKER := 9


## Drawn before this node, in this order: the pines, then the earth that hides
## their feet. The earth is a node of its own because its pictures repeat, and
## repeating is set per node; on the sprite sheets it would bleed the bottom
## row of one picture into the top of another.
var _pines: Node2D
var _earth: Node2D


func _init() -> void:
	_pines = Node2D.new()
	_pines.name = "Pines"
	_pines.show_behind_parent = true
	_pines.draw.connect(_draw_pines)
	add_child(_pines)
	_earth = Node2D.new()
	_earth.name = "Earth"
	_earth.show_behind_parent = true
	_earth.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_earth.draw.connect(_draw_earth)
	add_child(_earth)


func setup(new_slope: Slope) -> void:
	slope = new_slope


## Draw the whole hill again.
func refresh() -> void:
	queue_redraw()
	_pines.queue_redraw()
	_earth.queue_redraw()


## What the hill is made of and what lies on it. Call before set_palette.
func set_earth(
	is_rocky: bool, new_cover: String, new_cover_colour: Color,
	new_grows: Array, new_grow_density: float
) -> void:
	rocky = is_rocky
	cover = new_cover
	cover_colour = new_cover_colour
	grows = new_grows
	grow_density = new_grow_density


func set_palette(
	new_ground: Color, new_deep: Color, new_line: Color,
	new_tuft: Color, has_tufts: bool,
	new_stone: Color, new_stone_density: float
) -> void:
	ground = new_ground
	ground_deep = new_deep
	surface_line = new_line
	tuft = new_tuft
	tufted = has_tufts
	stone = new_stone
	stone_density = clampf(new_stone_density, 0.0, 1.0)
	refresh()


func _ready() -> void:
	# Quality changes how much scenery there is.
	Settings.changed.connect(refresh)


## The stretch of hill worth drawing, from x to y.
func _span() -> Vector2:
	return Vector2(
		maxf(focus_distance - span_behind, 0.0), focus_distance + span_ahead
	)


func _draw_pines() -> void:
	if slope != null and tree_density > 0.0:
		_draw_trees(_span().x, _span().y)


func _draw() -> void:
	if slope == null:
		return
	drawn_at = focus_distance
	var from := _span().x
	var to := _span().y

	# --- loose rock, UNDER the surface line ---
	# Drawn before the line so the line runs across each rock's foot. That
	# stroke is what makes a rock look bedded into the hill rather than
	# balanced on top of it about to roll away.
	if stone_density > 0.0:
		_draw_stones(from, to)

	# --- the surface line ---
	var surface := PackedVector2Array()
	var d := from
	while d < to:
		surface.append(Slope.to_pixels(slope.point_at_distance(d)))
		d += sample_step
	surface.append(Slope.to_pixels(slope.point_at_distance(to)))
	draw_polyline(surface, surface_line, 3.0, true)

	if hazards != null:
		for patch: HazardField.Patch in hazards.patches_between(from, to):
			_draw_patch(patch)

	# --- what grows, OVER the surface line, because it grows out of the soil ---
	if not grows.is_empty():
		_draw_flora(from, to)
	if tufted:
		_draw_tufts(from, to)


## The inside of the mountain, then the skin on top of it.
func _draw_earth() -> void:
	if slope == null:
		return
	var from := _span().x
	var to := _span().y
	var sheet := ROCK if rocky else SOIL
	var mean := ROCK_MEAN if rocky else SOIL_MEAN
	var top := ROCK_PEAK if rocky else SOIL_PEAK
	var m := Slope.PIXELS_PER_METRE
	# Counted from a whole number of tiles back, so the numbers stay small
	# however high he is and the pattern does not move when the span does.
	var origin := floorf(from / WALL_METRES.x) * WALL_METRES.x

	var tints := PackedColorArray()
	for row: Vector2 in WALL_ROWS:
		tints.append(SpriteTint.for_colour(
			ground.lerp(ground_deep, row.y), mean, top
		))
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	var uvs := PackedVector2Array()
	var columns := 0
	var d := from
	while true:
		var at := Slope.to_pixels(slope.point_at_distance(d))
		for r in WALL_ROWS.size():
			points.append(at + Vector2(0.0, WALL_ROWS[r].x * m))
			colours.append(tints[r])
			uvs.append(Vector2(d - origin, WALL_ROWS[r].x) / WALL_METRES)
		columns += 1
		if d >= to:
			break
		d = minf(d + sample_step, to)
	_mesh(points, colours, uvs, columns, WALL_ROWS.size(), sheet)

	_draw_cover(from, to, origin, sheet, mean, top)


## The skin: turf that hangs over the edge of the soil, snow lying in drifts,
## or a little loose grit. Its ragged lower edge comes from each point's own
## place on the hill, so it stays put as the camera moves.
func _draw_cover(
	from: float, to: float, origin: float, sheet: Texture2D,
	mean: float, peak: float
) -> void:
	var m := Slope.PIXELS_PER_METRE
	var light := SpriteTint.for_colour(cover_colour.lightened(0.06), mean, peak)
	var dark := SpriteTint.for_colour(cover_colour.darkened(0.16), mean, peak)
	var points := PackedVector2Array()
	var shade := PackedVector2Array()
	var colours := PackedColorArray()
	var shades := PackedColorArray()
	var uvs := PackedVector2Array()
	var first := floori(from / COVER_STEP)
	var last := ceili(to / COVER_STEP)
	for i in range(first, last + 1):
		var d := i * COVER_STEP
		var at := Slope.to_pixels(slope.point_at_distance(d))
		var deep := _cover_depth(i)
		points.append(at)
		points.append(at + Vector2(0.0, deep * m))
		shade.append(at)
		shade.append(at + Vector2(0.0, (deep + 0.16) * m))
		shades.append(Color(0.0, 0.0, 0.0, 0.42))
		shades.append(Color(0.0, 0.0, 0.0, 0.0))
		colours.append(light)
		colours.append(dark)
		# Finer than the wall, so it reads as a different stuff.
		uvs.append(Vector2((d - origin) * 2.0, 0.0) / WALL_METRES)
		uvs.append(Vector2((d - origin) * 2.0, deep * 2.0) / WALL_METRES)
	var columns := last - first + 1
	_mesh(shade, shades, PackedVector2Array(), columns, 2, null)
	# Snow is smooth. Everything else has the wall's grain in it.
	if cover == "snow":
		for i in colours.size():
			colours[i] = cover_colour.lightened(0.10) if i % 2 == 0 \
				else cover_colour.darkened(0.10)
		_mesh(points, colours, PackedVector2Array(), columns, 2, null)
	else:
		_mesh(points, colours, uvs, columns, 2, sheet)


func _cover_depth(i: int) -> float:
	var ragged := fposmod(sin(i * 12.9898) * 43758.5453, 1.0)
	var rolling := 0.5 + 0.25 * sin(i * 0.31) + 0.25 * sin(i * 0.137 + 1.7)
	match cover:
		"grass":
			return 0.20 + 0.20 * ragged + 0.10 * rolling
		"snow":
			return 0.22 + 0.42 * rolling + 0.03 * ragged
		"ice":
			return 0.14 + 0.14 * rolling + 0.12 * ragged
	return 0.10 + 0.10 * ragged + 0.06 * rolling


## `columns` by `rows` points, joined up into triangles here rather than left
## for draw_colored_polygon to work out, for _fill_between's reasons.
func _mesh(
	points: PackedVector2Array, colours: PackedColorArray,
	uvs: PackedVector2Array, columns: int, rows: int, sheet: Texture2D
) -> void:
	var corners := PackedInt32Array()
	for c in columns - 1:
		for r in rows - 1:
			var at := c * rows + r
			corners.append_array([
				at, at + 1, at + rows, at + rows, at + 1, at + rows + 1
			])
	RenderingServer.canvas_item_add_triangle_array(
		_earth.get_canvas_item(), corners, points, colours, uvs,
		PackedInt32Array(), PackedFloat32Array(),
		sheet.get_rid() if sheet != null else RID()
	)


## Fill between two lines with the same number of points.
##
## As triangles, joined up here. draw_colored_polygon has to work the triangles
## out for itself, and up the mountain - tens of thousands of pixels from the
## origin, where neighbouring points round together - it sometimes could not,
## and drew no ground at all for that frame.
func _fill_between(
	upper: PackedVector2Array, lower: PackedVector2Array, colour: Color
) -> void:
	var count := mini(upper.size(), lower.size())
	if count < 2:
		return
	var points := PackedVector2Array()
	var corners := PackedInt32Array()
	for i in count:
		points.append(upper[i])
		points.append(lower[i])
		if i > 0:
			var at := i * 2
			corners.append_array([at - 2, at - 1, at, at, at - 1, at + 1])
	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), corners, points, PackedColorArray([colour])
	)


## Grass, scrub or whatever this zone grows, in clumps along the surface.
##
## The clumps are Blender renders (tools/blender/make_scatter.py). Before
## them this drew each blade as a 1.6-pixel line, which at the game's zoom
## was a row of green scratches; the sheet gives real shading and a real
## silhouette for the same number of draw calls - fewer, in fact, since a
## clump is now one textured rect instead of up to four lines.
func _draw_tufts(from: float, to: float) -> void:
	var rng := RandomNumberGenerator.new()
	# Snap to the spacing grid so each tuft keeps its identity as the camera
	# moves and the span slides.
	var first := floorf(from / TUFT_SPACING)
	var last := ceilf(to / TUFT_SPACING)
	var tint := SpriteTint.for_colour(tuft, PLANT_MEAN, PLANT_PEAK)
	var i := first
	while i <= last:
		var d := i * TUFT_SPACING
		i += 1.0
		if d < 0.0:
			continue
		# Seed from the tuft's own index: same tuft, same look, forever.
		rng.seed = TUFT_SEED + int(i) * 7919
		if rng.randf() > 0.78 * Settings.detail():
			continue
		var at := d + rng.randf_range(-0.4, 0.4)
		# A fraction of the tile's natural size. The tile is square and the
		# grass fills about three quarters of its height, so the middle of
		# this range is a plant a third of a metre tall - which is what the
		# old line-drawn blades came out at.
		_draw_scatter(
			PLANT_SHEET, PLANT_TILE, PLANT_COLUMNS,
			rng.randi() % PLANT_VARIANTS,
			at, PLANT_TILE_METRES * rng.randf_range(0.30, 0.58),
			rng.randf() < 0.5, tint
		)


## Loose rock bedded into the hillside.
##
## New with the sheets: before this the ground was a bare coloured slab in
## the six zones that grow nothing, from the cliffs upward, and those are
## most of the game. Rock is the one thing that belongs on all eight.
func _draw_stones(from: float, to: float) -> void:
	var rng := RandomNumberGenerator.new()
	var first := floorf(from / STONE_SPACING)
	var last := ceilf(to / STONE_SPACING)
	var tint := SpriteTint.for_colour(stone, STONE_MEAN, STONE_PEAK)
	var i := first
	while i <= last:
		var d := i * STONE_SPACING
		i += 1.0
		if d < 0.0:
			continue
		rng.seed = STONE_SEED + int(i) * 6151
		# Drawn against the zone's density, NOT against a fixed chance, so a
		# scree slope can be strewn with rock and a meadow can have one every
		# twenty metres - from the same loop and the same grid.
		if rng.randf() > stone_density * Settings.detail():
			continue
		var at := d + rng.randf_range(-1.2, 1.2)
		# The rock fills about seven tenths of its tile, so this range is a
		# stone between a third of a metre and a metre across - small enough
		# that the boulder still reads as the big thing on the hill.
		_draw_scatter(
			STONE_SHEET, STONE_TILE, STONE_COLUMNS,
			rng.randi() % STONE_VARIANTS,
			at, STONE_TILE_METRES * rng.randf_range(0.26, 0.74),
			rng.randf() < 0.5, tint
		)


## Pines along the skyline, in two rows.
##
## Drawn before the ground, so the hill hides their feet, and UPRIGHT rather
## than along the normal like everything else here: grass follows the slope it
## grows on, a tree grows at the sky. The terrain is added to the world before
## the boulder and the climber, so these are always behind them.
func _draw_trees(from: float, to: float) -> void:
	var rng := RandomNumberGenerator.new()
	for row in 2:
		var near := row == 1
		var tint := SpriteTint.for_colour(
			foliage if near else foliage.lerp(Color(0.55, 0.66, 0.70), 0.38),
			TREE_MEAN, TREE_PEAK
		)
		for i in range(floori(from / TREE_SPACING), ceili(to / TREE_SPACING) + 1):
			rng.seed = hash(Vector3i(i, row, TREE_SEED))
			if i < 0 or rng.randf() > tree_density * Settings.detail():
				continue
			var d := (i + rng.randf_range(-0.4, 0.4)) * TREE_SPACING
			var tall := rng.randf_range(3.0, 4.8) if near \
				else rng.randf_range(2.2, 3.6)
			var size := Vector2(tall * TREE_TILE.x / TREE_TILE.y, tall) \
				* Slope.PIXELS_PER_METRE
			var foot := Slope.to_pixels(
				slope.point_at_distance(maxf(d, 0.0)) - Vector2(0.0, 0.25)
			)
			var variant := rng.randi() % 8
			_pines.draw_texture_rect_region(
				TREE_SHEET, Rect2(foot - Vector2(size.x * 0.5, size.y), size),
				SpriteTint.tile_rect(variant % 4, variant / 4, TREE_TILE),
				tint
			)


## Flowers in the meadow, ferns and mushrooms in the forest, drifts and ice
## crystals higher up. Beside the way, on the same seeded grid as the rest.
func _draw_flora(from: float, to: float) -> void:
	var rng := RandomNumberGenerator.new()
	for i in range(floori(from / FLORA_SPACING), ceili(to / FLORA_SPACING) + 1):
		rng.seed = hash(Vector2i(i, FLORA_SEED))
		if i < 0 or rng.randf() > grow_density * Settings.detail():
			continue
		_draw_scatter(
			FLORA_SHEET, FLORA_TILE, 4, int(grows[rng.randi() % grows.size()]),
			maxf((i + rng.randf_range(-0.35, 0.35)) * FLORA_SPACING, 0.0),
			FLORA_METRES * rng.randf_range(0.62, 1.0),
			rng.randf() < 0.5, Color.WHITE
		)


## A stretch of mud or ice.
##
## These always changed how the rock behaves and were never drawn, so the
## Glacier's ice was something you could only discover by losing the boulder
## on it. A skin along the surface shows exactly where it starts and stops -
## the same two numbers the physics uses - and the rendered lumps and shards
## on top say which of the two it is.
func _draw_patch(patch: HazardField.Patch) -> void:
	var icy := patch.kind == "ice"
	var colour := ICE_COLOUR if icy else MUD_COLOUR
	var above := PackedVector2Array()
	var below := PackedVector2Array()
	var steps := maxi(ceili((patch.to - patch.from) / 0.4), 4)
	for i in steps + 1:
		var t := float(i) / float(steps)
		var d := lerpf(patch.from, patch.to, t)
		var at := slope.point_at_distance(d)
		var normal := slope.normal_at(d)
		# Thick in the middle, gone at the ends.
		var depth := sqrt(sin(clampf(t, 0.01, 0.99) * PI))
		above.append(Slope.to_pixels(at + normal * 0.05 * depth))
		below.append(Slope.to_pixels(at - normal * (0.34 if icy else 0.24) * depth))
	_fill_between(above, below, colour)
	draw_polyline(above, colour.lightened(0.45 if icy else 0.16), 2.5, true)

	var tint := SpriteTint.for_colour(
		colour, ICE_MEAN if icy else MUD_MEAN, ICE_PEAK if icy else MUD_PEAK
	)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(patch.from)
	var d := patch.from + 0.9
	while d < patch.to - 0.7:
		_draw_scatter(
			ICE_SHEET if icy else MUD_SHEET, PATCH_TILE, 4, rng.randi() % 8,
			d, rng.randf_range(1.4, 2.0), rng.randf() < 0.5, tint
		)
		d += rng.randf_range(1.1, 1.7)
	if icy:
		for end: float in [patch.from, patch.to]:
			_draw_scatter(
				FLORA_SHEET, FLORA_TILE, 4, ICE_MARKER, end, FLORA_METRES * 1.1,
				end == patch.to, Color.WHITE
			)


## Draw one scatter tile standing on the hill at `distance`.
##
## `metres_wide` is how wide the TILE is drawn, in metres - not how wide the
## art inside it is, since the art does not reach the tile edges. The height
## comes from the tile's own pixel aspect, so a sheet can be re-rendered at a
## different shape without every caller having to be told about it.
##
## Both sheets put the ground plane on the tile's bottom edge, so the tile is
## drawn from -span up to the surface point rather than centred on it, and
## turned to stand along the surface normal. On a 30-degree slope an upright
## sprite looks like it was pasted on afterwards; on the normal it looks like
## it grew there.
func _draw_scatter(
	sheet: Texture2D, tile: Vector2, columns: int, variant: int,
	distance: float, metres_wide: float,
	flipped: bool, tint: Color
) -> void:
	var at := slope.point_at_distance(distance)
	var normal := slope.normal_at(distance)
	var width := metres_wide * Slope.PIXELS_PER_METRE
	var height := width * tile.y / tile.x
	var source := SpriteTint.tile_rect(variant % columns, variant / columns, tile)
	# metres-space y is up and pixel-space y is down, so the normal's y flips
	# on the way across. atan2(x, y) is the angle that takes the sprite's own
	# up vector onto it.
	var angle := atan2(normal.x, normal.y)
	# Mirroring doubles eight variants into sixteen for nothing, and stone
	# and scrub have no handedness to give the trick away.
	var facing := -1.0 if flipped else 1.0
	draw_set_transform(Slope.to_pixels(at), angle, Vector2(facing, 1.0))
	draw_texture_rect_region(
		sheet, Rect2(-width * 0.5, -height, width, height), source, tint
	)
	# Leave the canvas as it was found: whatever draws next - the surface
	# line, the next clump - expects an identity transform.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
