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

const CLOUD_SEED := 4242
const RIDGE_SEED := 1337

# --- the Blender sheets; see tools/blender/make_scenery.py
const PEAK_SHEET: Texture2D = preload("res://assets/sprites/peaks.png")
const PEAK_TILE := Vector2(256.0, 192.0)
const PEAK_MEAN := 0.585
const PEAK_PEAK := 0.825
const CLOUD_SHEET: Texture2D = preload("res://assets/sprites/clouds.png")
const CLOUD_TILE := Vector2(256.0, 128.0)
const CLOUD_MEAN := 0.725
const CLOUD_PEAK := 0.817
const VARIANTS := 8
const COLUMNS := 4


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
	var strips := 8
	for i in strips:
		var t0 := float(i) / float(strips)
		var t1 := float(i + 1) / float(strips)
		var above := top_colour.lerp(horizon_colour, pow(t0, 1.5))
		var below := top_colour.lerp(horizon_colour, pow(t1, 1.5))
		draw_polygon(
			PackedVector2Array([
				Vector2(0.0, t0 * h), Vector2(w, t0 * h),
				Vector2(w, t1 * h), Vector2(0.0, t1 * h),
			]),
			PackedColorArray([above, above, below, below])
		)

	if stars_visible:
		_draw_stars(w, h)
	if ridges_visible:
		_draw_ridges(w, h)
	if clouds_visible:
		_draw_clouds(w, h)


## Two ranges of peaks, the far one paler, taller and slower, so the hill has a
## world behind it rather than a void.
##
## Sized from the SHORT axis and stood just below where the hill leaves the
## screen. Sizing the width from the width and the height from the height made
## them needles on a phone held upright.
func _draw_ridges(w: float, h: float) -> void:
	var short := minf(w, h)
	var foot := minf(h * 0.56 + w * 0.30, h) + altitude_fraction * h * 0.22
	for ring in 2:
		var near := ring == 1
		var tall := short * (0.42 if near else 0.60)
		var wide := tall * PEAK_TILE.x / PEAK_TILE.y
		var spacing := wide * (0.74 if near else 0.60)
		var colour := ridge_near if near else ridge_far
		var tint := SpriteTint.for_colour(colour, PEAK_MEAN, PEAK_PEAK)
		_strip(
			PEAK_SHEET, PEAK_TILE, RIDGE_SEED + ring, spacing,
			camera_at.x * (0.06 if near else 0.02), w, wide,
			func(rng: RandomNumberGenerator, x: float) -> Rect2:
				var size := rng.randf_range(0.72, 1.0)
				return Rect2(
					x, foot - tall * size, wide * size, tall * size
				),
			tint, 1.0
		)
		draw_rect(Rect2(0.0, foot - 1.0, w, maxf(h - foot, 0.0) + 1.0), colour)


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
			0.85 * Settings.detail()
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
		draw_texture_rect_region(sheet, at, Rect2(
			Vector2(variant % COLUMNS, variant / COLUMNS) * tile, tile
		), tint)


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
