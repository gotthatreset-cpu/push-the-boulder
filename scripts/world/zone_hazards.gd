class_name ZoneHazards
extends Node
## The three hazards that are properties of a zone rather than objects in it:
## wind gusts, lightning, and low gravity.
##
## The placed hazards - mud, ice, rolling rocks - are scattered through the
## terrain by Mountain and load with their chunk. These three have nowhere to
## sit, so they live here and read the current zone each frame.
##
## Wind and lightning both run on the same pattern: an interval from the zone
## data, jittered, counted down, then fired. Jitter matters more than it
## sounds - a gust exactly every 7 seconds becomes a metronome you stop
## noticing, and the whole point is that it should catch you mid-push.

## Gusts ramp in and out rather than switching on, over this fraction of their
## duration at each end.
const GUST_RAMP := 0.3
const GUST_DURATION := 2.4

## Lightning is a flash, a delay, then the crack - because that is how distance
## works, and because the gap is what makes you flinch.
const STRIKE_FLASH_DELAY := 0.35

## A strike this close slips your grip. Further away it is only weather.
const STRIKE_NEAR_CHANCE := 0.35

@export var boulder_path: NodePath = ^"../World/Boulder"
@export var enabled: bool = true

var _boulder: Boulder2D
var _gust_timer: float = 0.0
var _gust_remaining: float = 0.0
var _gust_direction: float = 1.0
var _gust_strength: float = 0.0
var _strike_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

signal gust_started(strength: float, direction: float)
signal lightning_struck(near: bool)


func _ready() -> void:
	_rng.randomize()
	_boulder = get_node_or_null(boulder_path) as Boulder2D
	EventBus.run_started.connect(_on_run_started)
	_reset_timers()


func _exit_tree() -> void:
	if EventBus.run_started.is_connected(_on_run_started):
		EventBus.run_started.disconnect(_on_run_started)


func _on_run_started() -> void:
	_gust_remaining = 0.0
	_gust_strength = 0.0
	_reset_timers()


func _reset_timers() -> void:
	# A fresh run must not open with an immediate gust, so the first interval
	# is always a full one.
	_gust_timer = _next_gust_interval()
	_strike_timer = _next_strike_interval()


func _physics_process(delta: float) -> void:
	if GameState.cutscene:
		return
	if not enabled or _boulder == null or not GameState.run_active:
		return
	_apply_gravity()
	_tick_wind(delta)
	_tick_lightning(delta)


# -------------------------------------------------------------- low gravity

## Low gravity is the Space Ascent hazard, and it cuts both ways: the boulder
## is easier to push, and far harder to stop once it is moving.
func _apply_gravity() -> void:
	# NOTHING TO DO, DELIBERATELY. The rock reads the zone's gravity scale
	# itself inside step(). In three dimensions this function wrote
	# `gravity_scale` onto the rigid body every frame while the rock also
	# applied its own - two writers for one value, which is exactly the shape
	# of the bug that faded the 3D sun to black. One owner now; this hook
	# stays so the hazard table still has an entry to call.
	pass


# --------------------------------------------------------------------- wind

func _wind_strength() -> float:
	var wind: Dictionary = ZoneManager.current().get("wind", {})
	return float(wind.get("strength", 0.0))


func _next_gust_interval() -> float:
	var wind: Dictionary = ZoneManager.current().get("wind", {})
	var interval := float(wind.get("interval", 0.0))
	if interval <= 0.0:
		return INF
	return interval * _rng.randf_range(0.65, 1.35)


func _tick_wind(delta: float) -> void:
	if _gust_remaining > 0.0:
		_gust_remaining -= delta
		var elapsed := GUST_DURATION - _gust_remaining
		# Triangular ramp: in over the first 30%, out over the last 30%.
		var envelope := clampf(
			minf(elapsed, _gust_remaining) / (GUST_DURATION * GUST_RAMP), 0.0, 1.0
		)
		var force := _gust_direction * _gust_strength * envelope
		# ALONG the hill, not across it. In three dimensions a gust blew
		# sideways because a headwind "would just be a steeper slope"; in two
		# there is no sideways, and a head- or tail-wind is the honest
		# reading of weather on a mountain anyway.
		_boulder.apply_force(force)
		return

	if _wind_strength() <= 0.0:
		_gust_timer = INF
		return
	if _gust_timer == INF:
		_gust_timer = _next_gust_interval()

	_gust_timer -= delta
	if _gust_timer > 0.0:
		return

	_gust_strength = _wind_strength() * _rng.randf_range(0.75, 1.25)
	_gust_direction = 1.0 if _rng.randf() < 0.5 else -1.0
	_gust_remaining = GUST_DURATION
	_gust_timer = _next_gust_interval()

	GameState.bump("wind_gusts")
	gust_started.emit(_gust_strength, _gust_direction)
	EventBus.hazard_triggered.emit("wind_gust", _boulder.position)
	EventBus.camera_shake_requested.emit(0.22)


## True while a gust is blowing. The arms lean into it in Stage 6.
func is_gusting() -> bool:
	return _gust_remaining > 0.0


# ---------------------------------------------------------------- lightning

func _next_strike_interval() -> float:
	var lightning: Dictionary = ZoneManager.current().get("lightning", {})
	var per_minute := float(lightning.get("chance_per_minute", 0.0))
	if per_minute <= 0.0:
		return INF
	return (60.0 / per_minute) * _rng.randf_range(0.5, 1.5)


func _tick_lightning(delta: float) -> void:
	var lightning: Dictionary = ZoneManager.current().get("lightning", {})
	if float(lightning.get("chance_per_minute", 0.0)) <= 0.0:
		_strike_timer = INF
		return
	if _strike_timer == INF:
		_strike_timer = _next_strike_interval()

	_strike_timer -= delta
	if _strike_timer > 0.0:
		return
	_strike_timer = _next_strike_interval()
	_strike()


func _strike() -> void:
	var near := _rng.randf() < STRIKE_NEAR_CHANCE
	# Flash first. The white is bright but brief; the vignette and glow do the
	# rest of the work.
	EventBus.screen_flash_requested.emit(
		Color(1.0, 1.0, 1.0, 0.55 if near else 0.3), 0.14
	)
	lightning_struck.emit(near)
	EventBus.hazard_triggered.emit("lightning", _boulder.position)

	# Then, a beat later, the crack - and if it was close, your hands come off.
	await get_tree().create_timer(STRIKE_FLASH_DELAY).timeout
	if not is_instance_valid(_boulder) or not GameState.run_active:
		return
	EventBus.camera_shake_requested.emit(0.85 if near else 0.3)
	if near:
		GameState.bump("lightning_survived")
		_boulder.slip(0.75 * GameState.total_slip_severity())
		GameState.note_slip()
