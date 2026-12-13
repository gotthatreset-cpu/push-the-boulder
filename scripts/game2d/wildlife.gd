class_name Wildlife
extends Node2D
## Whoever else lives on the mountain.
##
## Deer, foxes, alpacas and wolves stand about on the hill up ahead, grazing.
## They look up when the boulder gets near, bolt a little way on, settle, and
## after a couple of those have had enough and leave. Ravens and eagles cross
## the sky. Nothing lives in space.
##
## Purely a picture: nothing here touches the boulder, the climb or the pay.
##
## The animals and their movements are Quaternius's (CC0), rendered by
## tools/blender/make_wildlife.py. assets/sprites/CREDITS.md has the sources.

const LAND: Texture2D = preload("res://assets/sprites/wildlife.png")
const BIRDS: Texture2D = preload("res://assets/sprites/wildlife_birds.png")
const TILE := Vector2(192.0, 192.0)
const FRAMES := 8
## Rows of each animal's three in the sheet.
const ROW_GRAZE := 0
const ROW_WALK := 1
const ROW_RUN := 2
## Frames 0-3 of the first row are the head going down, 4-7 the grazing.
const HEAD_STEPS := 4

## Metres a tile covers, as printed by make_wildlife.py, and metres of ground
## in one cycle of walking and of running.
const KINDS := {
	"deer": { "row": 0, "metres": 2.8, "walk": 1.5, "run": 2.9 },
	"stag": { "row": 3, "metres": 3.0, "walk": 1.6, "run": 3.0 },
	"fox": { "row": 6, "metres": 1.75, "walk": 0.8, "run": 1.7 },
	"wolf": { "row": 9, "metres": 2.6, "walk": 1.2, "run": 2.5 },
	"alpaca": { "row": 12, "metres": 3.3, "walk": 1.5, "run": 2.8 },
}
const BIRD_KINDS := {
	"eagle": { "row": 0, "metres": 2.5, "speed": 3.4, "beat": 1.1 },
	"raven": { "row": 1, "metres": 1.2, "speed": 4.2, "beat": 2.1 },
}

## Who lives where: the chance that a stretch has somebody on it, who, and
## what flies over.
const HABITAT := {
	"meadow": { "chance": 0.60, "land": ["deer", "deer", "fox"], "sky": "raven" },
	"forest": { "chance": 0.65, "land": ["stag", "deer", "fox"], "sky": "raven" },
	"cliffs": { "chance": 0.55, "land": ["alpaca", "alpaca", "fox"], "sky": "eagle" },
	"snowline": { "chance": 0.50, "land": ["wolf", "alpaca", "stag"], "sky": "eagle" },
	"glacier": { "chance": 0.40, "land": ["wolf"], "sky": "eagle" },
	"storm": { "chance": 0.25, "land": ["wolf"], "sky": "raven" },
	"clouds": { "chance": 0.0, "land": [], "sky": "eagle" },
}
## These keep company.
const HERDS := ["deer", "alpaca"]

## One chance of an animal every this many metres of hill.
const STRETCH := 28.0
## Metres of hill looked after, behind and ahead of the boulder.
const BEHIND := 18.0
const AHEAD := 26.0
const SEED := 4217

## Boulder this close, in metres: look up. This close: run.
const ALERT_AT := 6.0
const BOLT_AT := 3.7
const RUN_SPEED := 5.5
## Bolts a short way this many times, and then leaves for good.
const PATIENCE := 2
## And at once from a boulder doing more than this, in m/s: he runs over ground
## he knows, and they would be driven up the hill in front of him for ever.
const TOO_FAST := 2.5

const SKY_HALF_WIDTH := 20.0
const SKY_EVERY := Vector2(20.0, 45.0)


class Animal:
	var kind: String
	var stretch: int
	var at: float
	var facing: float = 1.0
	var running: bool = false
	var run_to: float = 0.0
	var speed: float = 0.0
	var bolts: int = 0
	## Cycles of the current gait.
	var phase: float = 0.0
	## 0 looking about, 1 nose in the grass.
	var head: float = 0.0
	var head_to: float = 0.0
	var hold: float = 0.0
	var walk_to: float = 0.0
	var clock: float = 0.0
	var rng := RandomNumberGenerator.new()


class Bird:
	var kind: String
	## Metres, y up, like Slope's points.
	var at: Vector2
	var going: Vector2
	var phase: float = 0.0
	## Seconds of holding the wings out still to go.
	var glide: float = 0.0
	var clock: float = 0.0


var slope: Slope
var boulder: Boulder2D
## Set by the world each frame.
var focus_distance: float = 0.0

var _animals: Array[Animal] = []
var _birds: Array[Bird] = []
## Stretches already looked at this time past.
var _seen: Dictionary = {}
var _last_focus: float = INF
var _sky_wait: float = 6.0
var _rng := RandomNumberGenerator.new()


func setup(new_slope: Slope) -> void:
	slope = new_slope
	_rng.seed = SEED


func animal_count() -> int:
	return _animals.size()


func bird_count() -> int:
	return _birds.size()


func _process(delta: float) -> void:
	if slope == null:
		return
	# A new run, or another camp: everybody is back where they live.
	if absf(focus_distance - _last_focus) > 30.0:
		_animals.clear()
		_birds.clear()
		_seen.clear()
	_last_focus = focus_distance

	_settle()
	for i in range(_animals.size() - 1, -1, -1):
		var animal := _animals[i]
		_live(animal, delta)
		if animal.at < focus_distance - BEHIND or animal.at > focus_distance + AHEAD + 6.0:
			_animals.remove_at(i)
	_fly(delta)

	if not _animals.is_empty() or not _birds.is_empty():
		visible = true
		queue_redraw()
	elif visible:
		visible = false  # nothing to draw, and what was drawn last is stale


## Somebody for each stretch that has just come into range. The same stretch
## always has the same animals.
func _settle() -> void:
	var first := maxi(int(ceilf((focus_distance - BEHIND) / STRETCH)), 1)
	var last := int(floorf((focus_distance + AHEAD - 8.0) / STRETCH))
	for index in range(first, last + 1):
		if not _seen.has(index):
			_seen[index] = true
			_settle_stretch(index)


func _settle_stretch(index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(index, SEED))
	var at := (float(index) + rng.randf_range(0.0, 0.28)) * STRETCH
	var height := slope.height_at_distance(at)
	var home := habitat_at(height)
	if home.is_empty() or rng.randf() >= float(home["chance"]) or _is_camp(height):
		return
	var land := home["land"] as Array
	var kind := String(land[rng.randi() % land.size()])
	var many := 2 if kind in HERDS and rng.randf() < 0.45 else 1
	for i in many:
		var animal := Animal.new()
		animal.kind = kind
		animal.stretch = index
		animal.rng.seed = hash(Vector3i(index, i, SEED))
		animal.at = at + i * animal.rng.randf_range(2.2, 3.0)
		animal.walk_to = animal.at
		animal.facing = 1.0 if animal.rng.randf() < 0.5 else -1.0
		animal.head_to = float(animal.rng.randi() % 2)
		animal.head = animal.head_to
		animal.hold = animal.rng.randf_range(0.5, 4.0)
		animal.clock = animal.rng.randf() * 10.0
		_animals.append(animal)


## Not through a tent.
func _is_camp(height: float) -> bool:
	for i in CampManager.count():
		var above := height - CampManager.altitude_of(i)
		if above > -1.0 and above < 4.5:
			return true
	return false


static func habitat_at(height: float) -> Dictionary:
	var zone := ZoneManager.zone(ZoneManager.index_at_height(height))
	return HABITAT.get(String(zone.get("id", "")), {})


# ------------------------------------------------------------------ on foot

func _live(animal: Animal, delta: float) -> void:
	animal.clock += delta
	var gap := INF
	var closing := 0.0
	if boulder != null:
		gap = animal.at - boulder.distance
		closing = maxf(boulder.velocity * signf(gap), 0.0)

	# The faster it comes, the sooner they go.
	if not animal.running and absf(gap) < BOLT_AT + closing * 0.6:
		animal.running = true
		animal.bolts += 1
		animal.facing = 1.0 if gap >= 0.0 else -1.0
		animal.phase = 0.0
		animal.run_to = animal.at + animal.facing * (
			animal.rng.randf_range(7.0, 10.0)
			if animal.bolts <= PATIENCE and closing < TOO_FAST else 1000.0
		)

	if animal.running:
		_run(animal, delta, gap, closing)
	else:
		_potter(animal, delta, absf(gap) < ALERT_AT + closing)


func _run(animal: Animal, delta: float, gap: float, closing: float) -> void:
	var left := (animal.run_to - animal.at) * animal.facing
	# Never caught: keep going for as long as the boulder is keeping up.
	if left < 3.0 and absf(gap) < ALERT_AT:
		animal.run_to += animal.facing * 3.0
		left += 3.0
	var top := maxf(RUN_SPEED, closing + 5.0)
	var wanted := clampf(left * 2.2, 0.9, top)
	animal.speed = move_toward(animal.speed, wanted, 14.0 * delta)
	var step := animal.speed * delta
	animal.at = maxf(animal.at + step * animal.facing, 0.0)
	animal.phase += step / float(KINDS[animal.kind][
		"run" if animal.speed > 2.0 else "walk"])
	if left <= 0.15 or animal.at <= 0.0:
		animal.running = false
		animal.speed = 0.0
		animal.walk_to = animal.at
		# Turns to see what that was.
		animal.facing = -animal.facing
		animal.head = 0.0
		animal.head_to = 0.0
		animal.hold = animal.rng.randf_range(1.5, 3.0)


## Grazing, looking about, and now and then a few steps to better grass.
func _potter(animal: Animal, delta: float, alarmed: bool) -> void:
	if alarmed:
		animal.walk_to = animal.at
		animal.head_to = 0.0
		animal.hold = maxf(animal.hold, 1.0)
		if boulder != null and animal.head < 0.3:
			animal.facing = signf(boulder.distance - animal.at)
	animal.head = move_toward(
		animal.head, animal.head_to, delta * (3.5 if alarmed else 1.6))

	var walk := animal.walk_to - animal.at
	if absf(walk) > 0.05:
		if animal.head > 0.05:
			return
		animal.facing = signf(walk)
		var step := minf(0.75 * delta, absf(walk))
		animal.at += step * animal.facing
		animal.phase += step / float(KINDS[animal.kind]["walk"])
		return

	animal.hold -= delta
	if animal.hold > 0.0:
		return
	if animal.head_to > 0.5:
		animal.head_to = 0.0
		animal.hold = animal.rng.randf_range(1.6, 4.0)
		if animal.rng.randf() < 0.45:
			animal.walk_to = maxf(
				animal.at + animal.rng.randf_range(0.8, 2.0)
					* (1.0 if animal.rng.randf() < 0.6 else -1.0), 0.0)
	else:
		animal.head_to = 1.0
		animal.hold = animal.rng.randf_range(3.5, 8.0)


func _frame_of(animal: Animal) -> Vector2i:
	if animal.running:
		return Vector2i(
			wrapi(floori(animal.phase * FRAMES), 0, FRAMES),
			ROW_RUN if animal.speed > 2.0 else ROW_WALK
		)
	if absf(animal.walk_to - animal.at) > 0.05 and animal.head <= 0.05:
		return Vector2i(wrapi(floori(animal.phase * FRAMES), 0, FRAMES), ROW_WALK)
	if animal.head >= 1.0:
		# There and back over the four grazing frames.
		var beat := wrapi(floori(animal.clock * 4.0), 0, 6)
		return Vector2i(HEAD_STEPS + (beat if beat < 4 else 6 - beat), ROW_GRAZE)
	return Vector2i(roundi(animal.head * (HEAD_STEPS - 1)), ROW_GRAZE)


# ------------------------------------------------------------------ in the air

func _fly(delta: float) -> void:
	_sky_wait -= delta
	if _sky_wait <= 0.0:
		_sky_wait = _rng.randf_range(SKY_EVERY.x, SKY_EVERY.y)
		if _birds.is_empty():
			_take_off()

	if _birds.is_empty():
		return
	var centre := slope.point_at_distance(focus_distance).x
	for i in range(_birds.size() - 1, -1, -1):
		var bird := _birds[i]
		bird.clock += delta
		bird.at += bird.going * delta
		if bird.glide > 0.0:
			bird.glide -= delta
		else:
			var before := floori(bird.phase)
			bird.phase += delta * float(BIRD_KINDS[bird.kind]["beat"])
			# Every few beats, hold them out and coast.
			if floori(bird.phase) > before and floori(bird.phase) % 3 == 0:
				bird.phase = float(floori(bird.phase))
				bird.glide = _rng.randf_range(1.2, 3.2) \
					if bird.kind == "eagle" else _rng.randf_range(0.2, 0.7)
		if (bird.at.x - centre) * signf(bird.going.x) > SKY_HALF_WIDTH:
			_birds.remove_at(i)


func _take_off() -> void:
	var here := slope.point_at_distance(focus_distance)
	var kind := String(habitat_at(here.y).get("sky", ""))
	if kind.is_empty():
		return
	var way := 1.0 if _rng.randf() < 0.65 else -1.0
	var speed := float(BIRD_KINDS[kind]["speed"])
	# Along the line of the hill, so they neither fly into it nor off the top.
	var rise := tan(slope.incline_at_distance(focus_distance))
	var height := _rng.randf_range(4.6, 6.4)
	var start := here + Vector2(
		-way * SKY_HALF_WIDTH * 0.95,
		-way * SKY_HALF_WIDTH * 0.95 * rise + height
	)
	for i in 1 if kind == "eagle" else _rng.randi_range(2, 4):
		var bird := Bird.new()
		bird.kind = kind
		bird.at = start + Vector2(
			-way * i * _rng.randf_range(1.0, 1.7), _rng.randf_range(-0.6, 0.6))
		bird.going = Vector2(way * speed, way * speed * rise)
		bird.phase = _rng.randf()
		bird.clock = _rng.randf() * 9.0
		_birds.append(bird)


# -------------------------------------------------------------------- drawing

func _draw() -> void:
	if slope == null:
		return
	for animal: Animal in _animals:
		var info: Dictionary = KINDS[animal.kind]
		var frame := _frame_of(animal)
		var side := float(info["metres"]) * Slope.PIXELS_PER_METRE
		var foot := Slope.to_pixels(
			slope.point_at_distance(animal.at)) + Vector2(0.0, 3.0)
		draw_set_transform(
			foot, -slope.incline_at_distance(animal.at),
			# Breathing.
			Vector2(animal.facing, 1.0 + 0.008 * sin(animal.clock * 2.3))
		)
		draw_texture_rect_region(
			LAND, Rect2(-side * 0.5, -side, side, side),
			Rect2(Vector2(frame.x, int(info["row"]) + frame.y) * TILE, TILE)
		)
	for bird: Bird in _birds:
		var info: Dictionary = BIRD_KINDS[bird.kind]
		var side := float(info["metres"]) * Slope.PIXELS_PER_METRE
		var bob := Vector2(0.0, sin(bird.clock * 1.7) * 5.0)
		draw_set_transform(
			Slope.to_pixels(bird.at) + bob,
			-atan2(bird.going.y, absf(bird.going.x)) * signf(bird.going.x) * 0.5,
			Vector2(signf(bird.going.x), 1.0)
		)
		draw_texture_rect_region(
			BIRDS, Rect2(-side * 0.5, -side * 0.5, side, side),
			Rect2(Vector2(
				wrapi(floori(bird.phase * FRAMES), 0, FRAMES), int(info["row"])
			) * TILE, TILE)
		)
	draw_set_transform(Vector2.ZERO)
