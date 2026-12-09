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

## Tufts are placed from a fixed seed so they do not crawl as the camera
## moves - the thing that would instantly give away that this is redrawn
## every frame.
const TUFT_SEED := 90210
const TUFT_SPACING := 1.1


func setup(new_slope: Slope) -> void:
	slope = new_slope


func set_palette(
	new_ground: Color, new_deep: Color, new_line: Color,
	new_tuft: Color, has_tufts: bool
) -> void:
	ground = new_ground
	ground_deep = new_deep
	surface_line = new_line
	tuft = new_tuft
	tufted = has_tufts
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

	# --- the surface line ---
	draw_polyline(surface, surface_line, 3.0, true)

	# --- tufts ---
	if tufted:
		_draw_tufts(from, to)


## Grass, scrub or whatever this zone grows, in little fans along the surface.
func _draw_tufts(from: float, to: float) -> void:
	var rng := RandomNumberGenerator.new()
	# Snap to the spacing grid so each tuft keeps its identity as the camera
	# moves and the span slides.
	var first := floorf(from / TUFT_SPACING)
	var last := ceilf(to / TUFT_SPACING)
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
		var jitter := rng.randf_range(-0.4, 0.4)
		var at := slope.point_at_distance(d + jitter)
		var normal := slope.normal_at(d + jitter)
		var base := Slope.to_pixels(at)
		var blades := rng.randi_range(2, 4)
		for b in blades:
			var height := rng.randf_range(0.16, 0.34)
			var sway := rng.randf_range(-0.42, 0.42)
			var tip_metres := at + normal * height + Vector2(sway * height, 0.0)
			draw_line(
				base + Vector2(rng.randf_range(-4.0, 4.0), 0.0),
				Slope.to_pixels(tip_metres),
				tuft, 1.6, true
			)
