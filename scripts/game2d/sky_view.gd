class_name SkyView
extends Node2D
## Sky, clouds and the ridges behind the hill.
##
## Drawn in SCREEN space on a CanvasLayer behind everything, so it costs the
## same whatever the camera is doing, and parallax is a multiplier on the
## camera position rather than a pile of ParallaxLayer nodes.
##
## This replaces the 3D SkyRig, and keeps the one piece of its logic that
## mattered: it owns the sky's COLOUR and nothing else owns it. The 3D build
## had SkyRig and ZoneVisuals both writing the sun, each multiplying the
## other's result, and the sun faded to black over a few zones. One writer
## per thing.

## Screen size to draw across. Set by the world each frame.
var view_size: Vector2 = Vector2(1280, 720)
## Camera position in pixels, for parallax.
var camera_at: Vector2 = Vector2.ZERO
## 0 at the bottom of the mountain, 1 in space. Drives everything.
var altitude_fraction: float = 0.0

var top_colour := Color(0.38, 0.60, 0.86)
var horizon_colour := Color(0.74, 0.85, 0.94)
var ridge_near := Color(0.52, 0.58, 0.60)
var ridge_far := Color(0.66, 0.72, 0.78)
var cloud_colour := Color(1.0, 1.0, 1.0, 0.82)
## Faded out above the clouds, where there is nothing left to see.
var ridges_visible: bool = true
var clouds_visible: bool = true
var stars_visible: bool = false
## How much of the cloud cover there is, 0 to 1.
var cloud_share: float = 0.7
## An unbroken floor of cloud where the ground used to be.
var cloud_sea: bool = false
## The sun: how bright, and what colour its light is. 0 hides it.
var sun: float = 1.0
## Where, as a share of the screen. Upright, lower: the top is all readouts.
var sun_at := Vector2(0.33, 0.20)
var sun_at_upright := Vector2(0.34, 0.31)
var sun_colour := Color(1.0, 0.95, 0.77)
## Wooded foothills in front of the mountains. Clear leaves them out.
var woods := Color.TRANSPARENT
## The Earth and the Moon, instead of a horizon.
var in_space: bool = false

const CLOUD_SEED := 4242
const RIDGE_SEED := 1337

# --- the Blender sheets; see tools/blender/make_scenery.py
const PEAK_SHEET: Texture2D = preload("res://assets/sprites/peaks.png")
const PEAK_TILE := Vector2(512.0, 384.0)
const PEAK_MEAN := 0.584
const PEAK_PEAK := 0.824
const CLOUD_SHEET: Texture2D = preload("res://assets/sprites/clouds.png")
const CLOUD_TILE := Vector2(256.0, 128.0)
const CLOUD_MEAN := 0.776
const CLOUD_PEAK := 0.843
# --- tools/blender/make_sky.py
const EARTH: Texture2D = preload("res://assets/sprites/earth.png")
const MOON: Texture2D = preload("res://assets/sprites/moon.png")
const VARIANTS := 8
const COLUMNS := 4


## White in the middle, nothing at the edge. Every glow here is this, tinted.
var _glow: GradientTexture2D


func _init() -> void:
	_glow = GradientTexture2D.new()
	_glow.width = 256
	_glow.height = 256
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.5)
	_glow.fill_to = Vector2(1.0, 0.5)
	_glow.gradient = Gradient.new()
	_glow.gradient.set_color(0, Color.WHITE)
	_glow.gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_glow.gradient.add_point(0.35, Color(1.0, 1.0, 1.0, 0.42))
	_glow.gradient.add_point(0.65, Color(1.0, 1.0, 1.0, 0.10))


func set_palette(
	top: Color, horizon: Color, near: Color, far: Color
) -> void:
	top_colour = top
	horizon_colour = horizon
	ridge_near = near
	ridge_far = far
	queue_redraw()


func _draw() -> void:
	var w := view_size.x
	var h := view_size.y

	# --- the sky gradient ---
	# A few strips with a colour at each corner, so it blends on its own. It
	# used to be flat bands, which showed as stripes across a tall phone.
	# It is palest where it meets the hill, not at the bottom of the screen: on
	# an upright phone those are far apart, and he stood against the dark.
	var low := _ground_line(w, h)
	var strips := 8
	for i in strips:
		var t0 := float(i) / float(strips)
		var t1 := float(i + 1) / float(strips)
		var above := top_colour.lerp(horizon_colour, pow(t0, 1.5))
		var below := top_colour.lerp(horizon_colour, pow(t1, 1.5))
		draw_polygon(
			PackedVector2Array([
				Vector2(0.0, t0 * low), Vector2(w, t0 * low),
				Vector2(w, t1 * low), Vector2(0.0, t1 * low),
			]),
			PackedColorArray([above, above, below, below])
		)

	if low < h:
		draw_rect(Rect2(0.0, low, w, h - low), horizon_colour)

	if stars_visible:
		_draw_stars(w, h)
	if sun > 0.0:
		_draw_sun(w, h)
	if in_space:
		_draw_space(w, h)
	if ridges_visible:
		_draw_ridges(w, h)
	if clouds_visible:
		_draw_clouds(w, h)
	if cloud_sea:
		_draw_cloud_sea(w, h)


## About where the hill leaves the left of the screen.
static func _ground_line(w: float, h: float) -> float:
	return minf(h * 0.56 + w * 0.30, h)


func _spot(at: Vector2, radius: float, colour: Color) -> void:
	draw_texture_rect(
		_glow, Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0),
		false, colour
	)


## Up and to the left, where the light on everything else comes from.
func _draw_sun(w: float, h: float) -> void:
	var short := minf(w, h)
	var at := (sun_at_upright if h > w else sun_at) * Vector2(w, h)
	# The wide glow is the sky's own haze lit up, not the sun's yellow: yellow
	# laid over blue is grey.
	if not in_space:
		_spot(at, short * 1.15, Color(horizon_colour.lerp(Color.WHITE, 0.45), 0.55 * sun))
	_spot(at, short * 0.22, Color(sun_colour.lerp(Color.WHITE, 0.35), 0.90 * sun))
	if sun > 0.5:
		draw_circle(
			at, short * (0.018 if in_space else 0.036),
			sun_colour.lerp(Color.WHITE, 0.6), true, -1.0, true
		)


## What is left of the sky once there is no air: two smudges of the Milky Way,
## the Moon, and the Earth he started from, smaller the higher he gets.
func _draw_space(w: float, h: float) -> void:
	var short := minf(w, h)
	for k in 6:
		var t := k / 5.0
		_spot(
			Vector2(w * lerpf(0.30, 1.0, t), h * lerpf(0.95, 0.02, t)),
			short * (0.46 + 0.10 * sin(k * 2.1)),
			Color(0.36, 0.34, 0.78, 0.15) if k % 2 == 0
				else Color(0.62, 0.34, 0.66, 0.11)
		)
	var moon := short * 0.085
	draw_texture_rect(
		MOON, Rect2(
			Vector2(w * 0.70, h * (0.36 if h > w else 0.17)),
			Vector2.ONE * moon * 2.0
		), false
	)
	var radius := short * lerpf(0.62, 0.48, altitude_fraction)
	var at := Vector2(w * 0.09, _ground_line(w, h) - short * 0.14)
	_spot(at, radius * 1.62, Color(0.30, 0.58, 1.0, 0.85))
	draw_texture_rect(
		EARTH, Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), false
	)


## Three ranges of peaks, each farther one paler, taller and slower, with mist
## lying between them, so the hill has a world behind it rather than a void.
##
## Sized from the SHORT axis and stood just below where the hill leaves the
## screen. Sizing the width from the width and the height from the height made
## them needles on a phone held upright.
func _draw_ridges(w: float, h: float) -> void:
	var short := minf(w, h)
	var foot := _ground_line(w, h) + altitude_fraction * short * 0.22
	for ring in (1 if cloud_sea else 3):
		var t := ring / 2.0
		var tall := short * lerpf(0.86, 0.46, t)
		var wide := tall * PEAK_TILE.x / PEAK_TILE.y
		var colour := ridge_far.lerp(horizon_colour, 0.35).lerp(ridge_near, t)
		_strip(
			PEAK_SHEET, PEAK_TILE, RIDGE_SEED + ring, wide * lerpf(0.52, 0.70, t),
			camera_at.x * lerpf(0.012, 0.06, t), w, wide,
			func(rng: RandomNumberGenerator, x: float) -> Rect2:
				var size := rng.randf_range(0.62, 1.0)
				return Rect2(
					x, foot - tall * size, wide * size, tall * size
				),
			SpriteTint.for_colour(colour, PEAK_MEAN, PEAK_PEAK), 1.0
		)
		_mist(w, h, foot - tall * 0.62, foot, colour.lerp(horizon_colour, 0.75))
	if woods.a > 0.0:
		_draw_woods(w, h, foot, short)


## Clear at the top, solid at `low` and below it.
func _mist(w: float, h: float, high: float, low: float, colour: Color) -> void:
	var clear := Color(colour, 0.0)
	draw_polygon(
		PackedVector2Array([
			Vector2(0.0, high), Vector2(w, high), Vector2(w, low), Vector2(0.0, low),
		]),
		PackedColorArray([clear, clear, colour, colour])
	)
	if low < h:
		draw_rect(Rect2(0.0, low, w, h - low), colour)


## Rolling foothills with pines along their backs, nearer than the mountains.
func _draw_woods(w: float, h: float, foot: float, short: float) -> void:
	for row in 2:
		var scrolled := camera_at.x * (0.10 if row == 0 else 0.16)
		var base := foot - short * (0.17 if row == 0 else 0.07)
		var colour := woods.lerp(horizon_colour, 0.42 if row == 0 else 0.10)
		var roll := func(x: float) -> float:
			var at := (x + scrolled) / short
			return base + short * (0.035 * sin(at * 3.1 + row * 2.0)
				+ 0.020 * sin(at * 7.3 + 1.0))
		var tall := short * (0.10 if row == 0 else 0.155)
		_strip(
			TerrainView.TREE_SHEET, TerrainView.TREE_TILE, RIDGE_SEED + 40 + row,
			tall * 0.40, scrolled, w, tall,
			func(rng: RandomNumberGenerator, x: float) -> Rect2:
				var size := rng.randf_range(0.6, 1.0) * tall
				return Rect2(
					x, roll.call(x + size * 0.25) - size * 0.94, size * 0.5, size
				),
			SpriteTint.for_colour(
				colour, TerrainView.TREE_MEAN, TerrainView.TREE_PEAK),
			0.72 * Settings.detail()
		)
		var line := PackedVector2Array([Vector2(0.0, h + 4.0)])
		for k in 33:
			var x := w * k / 32.0
			line.append(Vector2(x, minf(roll.call(x), h + 3.0)))
		line.append(Vector2(w, h + 4.0))
		draw_colored_polygon(line, colour)


## Cloud all the way to the horizon, seen from above it.
func _draw_cloud_sea(w: float, h: float) -> void:
	var short := minf(w, h)
	for row in 7:
		var t := row / 6.0
		var y := _ground_line(w, h) + short * lerpf(-0.38, 0.06, t)
		var wide := short * lerpf(0.32, 0.95, t)
		var tall := wide * CLOUD_TILE.y / CLOUD_TILE.x
		var colour := horizon_colour.lerp(Color.WHITE, lerpf(0.0, 0.85, t)) \
			.lerp(top_colour, 0.16 * (1.0 - t))
		_strip(
			CLOUD_SHEET, CLOUD_TILE, CLOUD_SEED + 20 + row, wide * 0.44,
			camera_at.x * lerpf(0.03, 0.14, t), w, wide * 1.3,
			func(rng: RandomNumberGenerator, x: float) -> Rect2:
				var size := rng.randf_range(0.75, 1.25)
				return Rect2(
					x, y - tall * size * rng.randf_range(0.62, 0.80),
					wide * size, tall * size
				),
			SpriteTint.for_colour(colour, CLOUD_MEAN, CLOUD_PEAK), 1.0
		)
		# Their undersides sink into the next row's mist.
		_mist(w, h, y - tall * 0.30, y + tall * 0.06, colour)


## Clouds, in two layers that move at different speeds. They drift with the
## climb rather than with time, so standing still does not animate the sky.
##
## Height WRAPS. It used to be the climb times a constant, so by about 130 m
## every cloud had slid off the screen and none ever came back.
func _draw_clouds(w: float, h: float) -> void:
	var short := minf(w, h)
	for layer in 2:
		var near := layer == 1
		var wide := short * (0.52 if near else 0.30)
		var tall := wide * CLOUD_TILE.y / CLOUD_TILE.x
		var speed := 0.19 if near else 0.10
		var reach := h * (0.46 if near else 0.58) + tall
		var rise := -camera_at.y * speed * 0.5
		var colour := cloud_colour
		colour.a *= 1.0 if near else 0.75
		_strip(
			CLOUD_SHEET, CLOUD_TILE, CLOUD_SEED + layer,
			wide * (2.1 if near else 1.7), camera_at.x * speed, w, wide * 1.6,
			func(rng: RandomNumberGenerator, x: float) -> Rect2:
				var size := rng.randf_range(0.7, 1.25)
				return Rect2(
					x + rng.randf_range(0.0, wide * 0.6),
					fposmod(rng.randf() * reach + rise, reach) - tall * size,
					wide * size, tall * size
				),
			SpriteTint.for_colour(colour, CLOUD_MEAN, CLOUD_PEAK),
			cloud_share * Settings.detail()
		)


## A row of sprites scrolling past, one per `spacing`.
##
## Each is seeded from its place in the WORLD. The old version counted from
## the left edge of the screen, so every time the row scrolled on by one the
## whole range changed shape at once.
func _strip(
	sheet: Texture2D, tile: Vector2, salt: int, spacing: float,
	scrolled: float, w: float, widest: float, place: Callable, tint: Color,
	share: float
) -> void:
	var rng := RandomNumberGenerator.new()
	for i in range(
		floori((scrolled - widest) / spacing), ceili((scrolled + w) / spacing) + 1
	):
		rng.seed = hash(Vector2i(i, salt))
		var variant := rng.randi() % VARIANTS
		var skipped := rng.randf() > share
		var at: Rect2 = place.call(rng, i * spacing - scrolled)
		if skipped:
			continue
		draw_texture_rect_region(
			sheet, at,
			SpriteTint.tile_rect(variant % COLUMNS, variant / COLUMNS, tile), tint
		)


## Stars, for the zones above the atmosphere.
func _draw_stars(w: float, h: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 60013
	var alpha := clampf((altitude_fraction - 0.62) / 0.3, 0.0, 1.0)
	if alpha <= 0.0:
		return
	for i in 150:
		# fposmod: fmod keeps the sign, so high up the climb every star
		# wrapped to a negative position and space had none in it.
		var at := Vector2(
			fposmod(rng.randf() * w * 3.0 - camera_at.x * 0.012, w),
			fposmod(rng.randf() * h * 2.0 - camera_at.y * 0.012, h)
		)
		var size := rng.randf_range(0.8, 2.1)
		draw_circle(at, size, Color(1.0, 1.0, 1.0, alpha * rng.randf_range(0.4, 1.0)))
