class_name TerrainView
extends Node2D
## Draws the hill: ground, surface line, and whatever grows on it.
##
## Geometry lives in Slope; this only draws, which is why Slope can be tested
## without a renderer and why the two never disagree about where the ground
## is - there is exactly one answer and this asks for it.
##
## ONLY THE VISIBLE SPAN IS DRAWN. The hill is unbounded, so every frame this
## walks from a little behind the camera to a little ahead of it and builds a
## polygon from the slope's own points. That is the 2D equivalent of the 3D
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
var focus_distance: float = 0.0

var ground: Color = Color(0.36, 0.42, 0.26)
var ground_deep: Color = Color(0.21, 0.24, 0.16)
var surface_line: Color = Color(0.48, 0.56, 0.32)
var tuft: Color = Color(0.43, 0.56, 0.26)
## Set false in zones with nothing growing on them.
var tufted: bool = true
var stone: Color = Color(0.55, 0.53, 0.50)
## How often a rock slot is actually filled. Set per zone: bare rock zones
## want a hillside strewn with it, a meadow wants the occasional one.
var stone_density: float = 0.3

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


func setup(new_slope: Slope) -> void:
	slope = new_slope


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
	queue_redraw()


func _draw() -> void:
	if slope == null:
		return
	var from := maxf(focus_distance - span_behind, 0.0)
	var to := focus_distance + span_ahead
	if to <= from:
		return

	# --- the surface, sampled along the hill ---
	var surface := PackedVector2Array()
	var d := from
	while d < to:
		surface.append(Slope.to_pixels(slope.point_at_distance(d)))
		d += sample_step
	surface.append(Slope.to_pixels(slope.point_at_distance(to)))
	if surface.size() < 2:
		return

	# --- the ground body: the surface, closed off underneath ---
	var depth := ground_depth * Slope.PIXELS_PER_METRE
	var body := PackedVector2Array(surface)
	body.append(surface[surface.size() - 1] + Vector2(0.0, depth))
	body.append(surface[0] + Vector2(0.0, depth))
	draw_colored_polygon(body, ground_deep)

	# A band of brighter earth just under the surface, so the ground has a
	# top rather than being one flat slab of colour.
	var band := PackedVector2Array(surface)
	var band_depth := 1.6 * Slope.PIXELS_PER_METRE
	for i in range(surface.size() - 1, -1, -1):
		band.append(surface[i] + Vector2(0.0, band_depth))
	draw_colored_polygon(band, ground)

	# --- loose rock, UNDER the surface line ---
	# Drawn before the line so the line runs across each rock's foot. That
	# 3-pixel stroke is what makes a rock look bedded into the hill rather
	# than balanced on top of it about to roll away.
	if stone_density > 0.0:
		_draw_stones(from, to)

	# --- the surface line ---
	draw_polyline(surface, surface_line, 3.0, true)

	# --- tufts, OVER the surface line, because grass grows out of the soil ---
	if tufted:
		_draw_tufts(from, to)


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
		if rng.randf() < 0.22:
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
		if rng.randf() > stone_density:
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
	var source := Rect2(
		float(variant % columns) * tile.x,
		float(variant / columns) * tile.y,
		tile.x, tile.y
	)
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
