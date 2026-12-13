class_name RandomEvents
extends Node
## The mountain's moods: short, unannounced things that happen mid-climb.
##
## Expected siblings (defaults match world_test.tscn):
##   Boulder
##   Mountain
##
## WHY THESE ARE NOT IN zone_hazards.gd
##
## Wind and lightning are properties of a zone - they are always on in Storm
## Peaks and never on in the Meadow. These are the opposite: they can happen
## anywhere, they are rare, and each one is a single moment with a beginning
## and an end. Mixing the two would mean one file deciding both "what is the
## weather here" and "what just happened", which are different questions.
##
## WHY THEY ARE NOT ALL GOOD
##
## A random event that is always a gift is just a slot machine. Tailwind and
## the falling star help; a rockslide is the mountain having an opinion. The
## weights below are deliberately tilted toward the good ones, because the
## climb is punishing enough without a coin flip making it worse.

## An event cannot fire until this far into a run - opening with one would read
## as a scripted part of the level rather than a surprise.
const GRACE_SECONDS := 12.0

## Mean seconds between events, jittered hard either side.
@export var mean_interval: float = 55.0
@export var enabled: bool = true
@export var boulder_path: NodePath = ^"../World/Boulder"
@export var slope_path: NodePath = ^"../World/Slope"

## id, display name, description, weight, and how long it lasts.
const EVENTS: Array[Dictionary] = [
	{
		"id": "tailwind",
		"name": "Tailwind",
		"desc": "The wind is behind you for once.",
		"weight": 3.0,
		"duration": 14.0,
	},
	{
		"id": "falling_star",
		"name": "Falling Star",
		"desc": "Something came down nearby, and it is glowing.",
		"weight": 2.0,
		"duration": 0.0,
	},
	{
		"id": "rockslide",
		"name": "Rockslide",
		"desc": "The whole slope above you has let go.",
		"weight": 1.2,
		"duration": 0.0,
	},
	{
		"id": "clear_air",
		"name": "Clear Air",
		"desc": "The mountain is, briefly, not trying to kill you.",
		"weight": 2.0,
		"duration": 20.0,
	},
]

## Tailwind adds this many newtons of help. Comparable to a few levels of
## Strength, so it is felt without deciding the run.
const TAILWIND_FORCE := 900.0

## Clear Air halves how often your grip fails.
const CLEAR_AIR_SLIP_SCALE := 0.45

var _boulder: Boulder2D
var _slope: Slope
var _timer: float = 0.0
var _active_id: String = ""
var _active_remaining: float = 0.0
var _rng := RandomNumberGenerator.new()

signal event_started(id: String)
signal event_ended(id: String)


func _ready() -> void:
	_rng.randomize()
	_boulder = get_node_or_null(boulder_path) as Boulder2D
	_slope = get_node_or_null(slope_path) as Slope
	EventBus.run_started.connect(_on_run_started)
	EventBus.run_ended.connect(_on_run_ended)
	_reset_timer()


func _exit_tree() -> void:
	if EventBus.run_started.is_connected(_on_run_started):
		EventBus.run_started.disconnect(_on_run_started)
	if EventBus.run_ended.is_connected(_on_run_ended):
		EventBus.run_ended.disconnect(_on_run_ended)


func _on_run_started() -> void:
	_end_active()
	_reset_timer()


func _on_run_ended(_peak: float, _grit: float) -> void:
	_end_active()


## Make every event from here on follow from `value`. The playtests call this:
## a test that meets a different sequence each run fails now and then for
## reasons nobody can reproduce.
func reseed(value: int) -> void:
	_rng.seed = value
	_reset_timer()


func _reset_timer() -> void:
	_timer = GRACE_SECONDS + mean_interval * _rng.randf_range(0.5, 1.5)


# ------------------------------------------------------------------- queries

func active_id() -> String:
	return _active_id


func is_active(id: String) -> bool:
	return _active_id == id


## Extra newtons from whatever is happening. Read by the player.
func bonus_push_force() -> float:
	return TAILWIND_FORCE if _active_id == "tailwind" else 0.0


## Multiplier on how likely the player's grip is to fail. Read by the player.
func slip_chance_scale() -> float:
	return CLEAR_AIR_SLIP_SCALE if _active_id == "clear_air" else 1.0


func seconds_remaining() -> float:
	return maxf(_active_remaining, 0.0)


# -------------------------------------------------------------------- ticking

func _process(delta: float) -> void:
	if GameState.cutscene:
		return
	if not enabled or not GameState.run_active:
		return

	if _active_remaining > 0.0:
		_active_remaining -= delta
		if _active_remaining <= 0.0:
			_end_active()
		return

	_timer -= delta
	if _timer > 0.0:
		return
	_reset_timer()
	_fire(_pick())


## Weighted pick over the events that make sense here. A falling star needs
## somewhere to land and a rockslide needs a slope above you, so both are
## skipped if there is no mountain to put them on.
func _pick() -> Dictionary:
	var candidates: Array[Dictionary] = []
	var total := 0.0
	for event: Dictionary in EVENTS:
		var id := String(event["id"])
		if id == "falling_star" and _slope == null:
			continue
		# Announcing that the whole slope has let go, over a meadow with no
		# loose rock on it, is worse than no event.
		if id == "rockslide" and _loose_rocks_above().is_empty():
			continue
		candidates.append(event)
		total += float(event["weight"])

	if candidates.is_empty() or total <= 0.0:
		return {}
	var roll := _rng.randf() * total
	for event: Dictionary in candidates:
		roll -= float(event["weight"])
		if roll <= 0.0:
			return event
	return candidates[-1]


func _fire(event: Dictionary) -> void:
	if event.is_empty():
		return
	var id := String(event["id"])

	GameState.bump("events_seen")
	EventBus.random_event_started.emit(id, String(event["name"]), String(event["desc"]))
	event_started.emit(id)

	match id:
		"falling_star":
			_falling_star()
		"rockslide":
			_rockslide()
		_:
			pass

	var duration := float(event["duration"])
	if duration > 0.0:
		_active_id = id
		_active_remaining = duration
		_publish()
	# Instant events have no "end" to announce; they simply happened.


func _end_active() -> void:
	if _active_id.is_empty():
		return
	var id := _active_id
	_active_id = ""
	_active_remaining = 0.0
	_publish()
	EventBus.random_event_ended.emit(id)
	event_ended.emit(id)


## Write the active event's effects onto GameState.
##
## The player needs to know about a tailwind, but giving it a NodePath to this
## node would couple the character to the world's layout. GameState already
## carries the other non-upgrade modifiers (Legend, boulder), so these go in
## the same place and the player reads them the same way.
func _publish() -> void:
	GameState.event_push_bonus = bonus_push_force()
	GameState.event_slip_scale = slip_chance_scale()


# ------------------------------------------------------------------- the events

## A cache, dropped in just above the player, free of the usual placement
## rules. Its segment index is negative so it can never collide with - or be
## suppressed by - a cache the terrain placed.
func _falling_star() -> void:
	if _boulder == null or _slope == null:
		return
	# Fourteen metres up the path from where the rock is now: close enough to
	# be worth the detour, far enough that you have to choose to go for it.
	# Fourteen metres up the hill from where the rock is now.
	var distance := _boulder.distance + 14.0

	# Negative, and unique per drop, so it is always collectable.
	var id := -1 - int(GameState.counter_of("events_seen"))
	var cache := StardustCache2D.make(id, 2 + _rng.randi_range(0, 2))
	cache.place(_slope, distance)
	add_child(cache)
	EventBus.screen_flash_requested.emit(Color(0.86, 0.82, 1.0, 0.2), 0.5)


## Loose rocks up the hill from the boulder that have not let go yet.
func _loose_rocks_above() -> Array[RollingRock2D]:
	var found: Array[RollingRock2D] = []
	if _boulder == null or _slope == null:
		return found
	for node: Node in get_tree().get_nodes_in_group("rolling_rock"):
		var rock := node as RollingRock2D
		if rock != null and not rock.released \
				and rock.distance >= _boulder.distance:
			found.append(rock)
	return found


## All of them, let go at once.
func _rockslide() -> void:
	var released := 0
	for rock: RollingRock2D in _loose_rocks_above():
		rock.release()
		released += 1

	GameState.bump("rocks_released", float(released))
	if released > 0:
		GameState.bump("rockslides")
		EventBus.camera_shake_requested.emit(0.7)
