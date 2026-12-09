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
	# Drawn as a stack of bands rather than a shader: a dozen quads costs
	# nothing and keeps the whole game shader-free, which matters because
	# shaders were where the 3D build's grass went black.
	var bands := 24
	for i in bands:
		var t0 := float(i) / float(bands)
		var t1 := float(i + 1) / float(bands)
		var colour := top_colour.lerp(horizon_colour, pow(t0, 1.5))
		draw_rect(Rect2(0.0, t0 * h, w, (t1 - t0) * h + 1.0), colour)

	if stars_visible:
		_draw_stars(w, h)
	if ridges_visible:
		_draw_ridges(w, h)
	if clouds_visible:
		_draw_clouds(w, h)


## Two ranges of peaks, the far one paler and slower, so the hill has a world
## behind it rather than a void. The 3D build shipped without these at first
## and the path read as a plank floating in nothing.
func _draw_ridges(w: float, h: float) -> void:
	var rng := RandomNumberGenerator.new()
	for ring in 2:
		var far := ring == 0
		var parallax := 0.02 if far else 0.06
		var colour := ridge_far if far else ridge_near
		var base_y := h * (0.70 if far else 0.80)
		var peak_h := h * (0.16 if far else 0.22)
		var spacing := w * (0.17 if far else 0.26)
		rng.seed = RIDGE_SEED + ring * 31

		var offset := fmod(-camera_at.x * parallax, spacing)
		var points := PackedVector2Array()
		points.append(Vector2(-spacing, h))
		var x := -spacing + offset
		var index := 0
		while x < w + spacing * 2.0:
			rng.seed = RIDGE_SEED + ring * 31 \
				+ int(floor((x - offset) / spacing)) * 104729
			var height := peak_h * rng.randf_range(0.55, 1.0)
			points.append(Vector2(x, base_y - height))
			points.append(Vector2(x + spacing * 0.5, base_y + peak_h * 0.08))
			x += spacing
			index += 1
		points.append(Vector2(x, h))
		draw_colored_polygon(points, colour)


## Flat lozenge clouds. They drift with altitude rather than with time, so
## standing still does not animate the sky.
func _draw_clouds(w: float, h: float) -> void:
	var rng := RandomNumberGenerator.new()
	var band := w * 0.42
	var offset := fmod(-camera_at.x * 0.10, band)
	var x := -band + offset
	while x < w + band:
		rng.seed = CLOUD_SEED + int(floor((x - offset) / band)) * 15485863
		var y := h * rng.randf_range(0.06, 0.42) + camera_at.y * 0.05
		var scale := rng.randf_range(0.6, 1.3)
		if y > -h and y < h:
			_cloud(Vector2(x + rng.randf_range(0.0, band * 0.5), y), scale)
		x += band
	# A second, nearer band moving faster.
	var band2 := w * 0.66
	var offset2 := fmod(-camera_at.x * 0.19, band2)
	var x2 := -band2 + offset2
	while x2 < w + band2:
		rng.seed = CLOUD_SEED + 7 + int(floor((x2 - offset2) / band2)) * 32452843
		var y2 := h * rng.randf_range(0.02, 0.30) + camera_at.y * 0.09
		if y2 > -h and y2 < h:
			_cloud(Vector2(x2 + rng.randf_range(0.0, band2 * 0.4), y2),
				rng.randf_range(1.0, 1.8))
		x2 += band2


## One cloud: overlapping circles with a flat bottom, which is the cheapest
## shape that still reads as cumulus.
func _cloud(at: Vector2, scale: float) -> void:
	var r := 22.0 * scale
	draw_circle(at, r, cloud_colour)
	draw_circle(at + Vector2(r * 0.9, r * 0.18), r * 0.78, cloud_colour)
	draw_circle(at + Vector2(-r * 0.85, r * 0.22), r * 0.70, cloud_colour)
	draw_circle(at + Vector2(r * 0.25, -r * 0.42), r * 0.66, cloud_colour)
	draw_rect(Rect2(at.x - r * 1.5, at.y, r * 3.0, r * 0.55), cloud_colour)


## Stars, for the zones above the atmosphere.
func _draw_stars(w: float, h: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 60013
	var alpha := clampf((altitude_fraction - 0.62) / 0.3, 0.0, 1.0)
	if alpha <= 0.0:
		return
	for i in 150:
		var at := Vector2(
			fmod(rng.randf() * w * 3.0 - camera_at.x * 0.012, w),
			fmod(rng.randf() * h * 2.0 - camera_at.y * 0.012, h)
		)
		var size := rng.randf_range(0.8, 2.1)
		draw_circle(at, size, Color(1.0, 1.0, 1.0, alpha * rng.randf_range(0.4, 1.0)))
