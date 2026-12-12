class_name StardustCache2D
extends Node2D
## A cache of Stardust sitting on the hill, waiting to be rolled over.
##
## COLLECTION IS A DISTANCE TEST, not a physics overlap. The 3D version used
## an Area3D and had to defer `set_monitoring` out of its own `body_entered`
## callback, because Godot refuses that change mid-callback - it logged an
## error on every single pickup while every test still passed, and was caught
## only by grepping the output for ERROR. Along one line, "has the rock passed
## this point" is a subtraction, and that whole class of bug cannot happen.

signal collected(amount: int)

## Stable id, so a cache collected once stays collected across runs.
var id: int = 0
var amount: int = 1
var distance: float = 0.0
var taken: bool = false

var _slope: Slope = null
var _bob: float = 0.0

## Metres either side that count as rolling over it.
const PICKUP_RADIUS := 1.6

# --- tools/blender/make_scenery.py: one cluster, turned right round
const SHEET: Texture2D = preload("res://assets/sprites/crystal.png")
const SHEET_TILE := Vector2(128.0, 128.0)
const SHEET_FRAMES := 16
const SHEET_COLUMNS := 4
const SHEET_METRES := 1.2
const SHEET_MEAN := 0.636
const SHEET_PEAK := 0.782
const GLOW := Color(0.78, 0.74, 1.0)


static func make(new_id: int, new_amount: int) -> StardustCache2D:
	var cache := StardustCache2D.new()
	cache.id = new_id
	cache.amount = maxi(new_amount, 1)
	cache.name = "StardustCache%d" % new_id
	return cache


func _ready() -> void:
	# A cache rebuilt for a segment you have already cleared must come back
	# already taken, whether or not anyone calls place() on it. This is the
	# exploit guard: placement is deterministic, so without it a cache would
	# be re-collectable every time its stretch of hill came back.
	if GameState.collected_caches.has(id):
		taken = true
		hide()


func place(slope: Slope, at_distance: float) -> void:
	_slope = slope
	distance = at_distance
	if slope != null:
		position = Slope.to_pixels(
			slope.point_at_distance(distance)
			+ slope.normal_at(distance) * 0.55
		)
	add_to_group("stardust_cache")
	if GameState.collected_caches.has(id):
		taken = true
		hide()


func _process(delta: float) -> void:
	if taken:
		return
	_bob += delta * 2.4
	queue_redraw()


func is_taken() -> bool:
	return taken or GameState.collected_caches.has(id)


## Check whether the rock has reached this cache.
func check(boulder_distance: float, boulder_radius: float) -> void:
	if is_taken():
		return
	if absf(boulder_distance - distance) > PICKUP_RADIUS + boulder_radius:
		return
	collect()


## Take it. Idempotent: collecting a cache twice pays once, which is the
## exploit the collected set exists to close.
func collect() -> void:
	if is_taken():
		taken = true
		hide()
		return
	taken = true
	GameState.collected_caches[id] = true
	GameState.bump("caches_found")
	GameState.award_stardust(amount, position)
	EventBus.cache_found.emit(amount, position)
	collected.emit(amount)
	hide()


func _draw() -> void:
	if taken:
		return
	var at := Vector2(0.0, -14.0 + sin(_bob) * 4.0)
	var pulse := 0.5 + 0.5 * sin(_bob * 1.3)
	for ring in 4:
		draw_circle(at, 14.0 + ring * 7.0 + pulse * 3.0, Color(GLOW, 0.10))

	var frame := wrapi(int(_bob / TAU * 0.5 * SHEET_FRAMES), 0, SHEET_FRAMES)
	var size := Vector2.ONE * SHEET_METRES * Slope.PIXELS_PER_METRE
	draw_texture_rect_region(
		SHEET, Rect2(at - size * 0.5, size),
		Rect2(Vector2(frame % SHEET_COLUMNS, frame / SHEET_COLUMNS) * SHEET_TILE,
			SHEET_TILE),
		SpriteTint.for_colour(Color(0.80, 0.74, 1.0), SHEET_MEAN, SHEET_PEAK)
	)
