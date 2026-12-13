class_name Pusher
extends Node
## The act of pushing: stamina, force, slips and second wind.
##
## This is the gameplay half of the old Player, lifted out of it with the
## formulas untouched. It owns no visuals - the Climber draws, this decides -
## which is why the whole thing is testable without a renderer.
##
## Everything here was already balanced across six stages and audited by the
## pacing tests. The 2D port changes WHERE the force is applied, never HOW
## MUCH, so the upgrade curves, the stamina economy and the slip rates all
## carry over exactly.

## Newtons at 1x Strength. Must beat m*g*sin(incline) to climb at all.
##
## 3600 in the 3D build, where the rock also got topspin from the hand
## position and kept momentum through contact. The 2D simulation has neither,
## and at 3600 a first run peaked at 2.74 m against the 3.30 m the whole
## upgrade economy was balanced around - close enough to look right and far
## enough to put the first zone boundary out of reach in a single run.
##
## Raised to restore the original pacing, not to make the game easier: every
## upgrade multiplies this, so the curves keep their shape.
@export var base_push_force: float = 4300.0
@export var stamina_drain: float = 8.0

@export_group("Auto push")
## The climber pushes on his own, and does not stop until the bar is empty.
## There is no resting: one bar is one climb. Holding is a harder shove.
@export var auto_push: bool = true
## Below this ratio of the bar, random micro-slips start.
@export var slip_danger_ratio: float = 0.18
## Chance per second of a micro-slip at zero stamina, before Grip upgrades.
@export var slip_chance_per_second: float = 0.6
@export var ice_slip_multiplier: float = 2.6

## Holding the button is a harder, quicker shove that empties the bar faster. It
## gets past a steep bit he would stall on, and it saves time; it does not make
## the bar go further, so leaving him to it is never a mistake.
const SHOVE_FORCE := 1.25
const SHOVE_DRAIN := 1.3

## On ground he has climbed before he knows the way: this many times his pace,
## up to a limit in metres per second, strength allowing. It fades to his ordinary pace over
## the last stretch below his record.
##
## A lost boulder means starting from the bottom. At walking pace that was two
## hours of old ground late in the game before anything new happened.
const KNOWN_GROUND_PACE := 5.0
const KNOWN_GROUND_LIMIT := 28.0
## Metres below his record over which it fades, or a third of the record if that
## is less, so that it works from the very first climbs.
const KNOWN_GROUND_FADE := 60.0
## And it tires him this much as much as new ground does. This is what lets one
## bar that never refills reach four thousand metres: nearly all of it is spent
## on height he has not had before.
const KNOWN_GROUND_DRAIN := 0.35
## New ground tires him more the thinner the air: the zone's effort to this
## power. Endurance grows forty-fold over a game, and without this one bar came
## to last twenty minutes.
const THIN_AIR_DRAIN := 0.5

var boulder: Boulder2D = null

var _shoving: bool = false
var _stamina: float = 100.0
var _bar_size: float = 100.0
var _pushing: bool = false
var _was_pushing: bool = false
var _exhausted: bool = false
var _second_wind_used: bool = false
## Seconds left in which pushing does not tire him. A hero power gives these.
var fresh_for: float = 0.0
## Seconds left of having lost the rock.
var _slip_timer: float = 0.0


func _ready() -> void:
	# AudioManager finds whoever is pushing by group, for breathing and
	# grunts. It was the Player in three dimensions; it is this now.
	add_to_group("player")


## `bar` is how full he starts: full, unless he is picking up where he was.
func reset(bar: float = 1.0) -> void:
	_bar_size = GameState.stamina_max
	_stamina = _bar_size * clampf(bar, 0.01, 1.0)
	GameState.stamina_left = stamina_ratio()
	_pushing = false
	_was_pushing = false
	_exhausted = false
	_second_wind_used = false
	_slip_timer = 0.0
	fresh_for = 0.0
	EventBus.stamina_changed.emit(_stamina, GameState.stamina_max)


func stamina_ratio() -> float:
	return clampf(_stamina / maxf(GameState.stamina_max, 0.001), 0.0, 1.0)


func is_pushing() -> bool:
	return _pushing


## Share of stamina below which the hands start to slip, upgrades included.
func danger_ratio() -> float:
	return slip_danger_ratio * GameState.slip_danger_mult


func is_slipping() -> bool:
	return _slip_timer > 0.0


func is_exhausted() -> bool:
	return _exhausted


## One step of the push. `wants_push` is the player holding the button; the
## auto-pusher decides on its own on top of that.
## Returns the force in newtons to apply along the hill.
func step(delta: float, wants_push: bool) -> float:
	if _slip_timer > 0.0:
		_slip_timer -= delta

	_shoving = wants_push
	var wants := (auto_push and GameState.run_active) or wants_push

	_pushing = wants and not _exhausted and _stamina > 0.0 \
		and _slip_timer <= 0.0 and boulder != null

	var force := 0.0
	if _pushing:
		force = _push_force()

	# Helpers and a tailwind are not your arms and do not weaken as you tire:
	# "the whole point of a mechanical arm is that it does not get tired".
	# It only stops when the rock is genuinely away from you.
	if boulder != null and _slip_timer <= 0.0:
		force += _assist_force()

	_update_stamina(delta)

	# Edge-triggered, so listeners animate on the change rather than every
	# frame. The 3D build declared this signal and never emitted it, which
	# meant the helper figures would never have animated - caught only by
	# grepping for who emitted what.
	if _pushing != _was_pushing:
		_was_pushing = _pushing
		EventBus.push_state_changed.emit(_pushing)

	return force


## A snapshot for the playtest trace, which is how the "boulder outruns the
## player" bug was found in the 3D build.
func get_push_debug() -> Dictionary:
	return {
		"pushing": _pushing,
		"exhausted": _exhausted,
		"slipping": is_slipping(),
		"stamina_ratio": stamina_ratio(),
		"force_factor": _force_factor(),
		"speed_factor": _speed_factor(),
		"boulder_speed": boulder.velocity if boulder != null else 0.0,
	}


## Your own arms. Weaker as the bar runs low.
func _push_force() -> float:
	# Mud robs you of most of the push; ice leaves it alone and takes the
	# rock's rolling resistance instead.
	var factor := _force_factor() * _speed_factor() * boulder.surface_push_mult()

	# Scaled by Strength and by the Legend bonus.
	return base_push_force * GameState.total_push_mult() * factor \
		* (SHOVE_FORCE if _shoving else 1.0)


## Everything pushing that is not your arms. Subject to the speed taper -
## nothing can outrun the rock - but not to stamina.
func _assist_force() -> float:
	return (GameState.helper_push_force + GameState.event_push_bonus) \
		* _speed_factor()


func _force_factor() -> float:
	var ratio := stamina_ratio()
	return clampf(remap(ratio, 0.0, 0.3, 0.7, 1.0), 0.7, 1.0)


## You cannot push something faster than you can walk behind it.
##
## Without this the rock accelerates away under a constant force and every run
## ends with it escaping UP-hill, which is both wrong and unwinnable. Tapering
## the force to zero as the rock reaches walking pace gives the climb a
## natural terminal speed.
##
## It also keeps the upgrade trees distinct: Strength pushes a heavier rock up
## a steeper slope, while Gear raises this ceiling and so makes the climb
## genuinely faster.
func _speed_factor() -> float:
	if boulder == null:
		return 0.0
	var pace := walking_pace()
	return clampf(
		inverse_lerp(
			# Longer arms stay on the rock for more of its roll. This was a
			# fixed 1.15, which is where GameState.reach starts.
			pace * GameState.reach,
			pace * 0.55,
			boulder.velocity
		),
		0.0, 1.0
	)


## How fast he can keep up with the rock here, in metres per second.
func walking_pace() -> float:
	var pace := GameState.push_walk_speed
	var shove := SHOVE_FORCE if _shoving else 1.0
	# Reach and a shove raise the speed the boulder really gets to, so the
	# limit is on the product. Unchecked it ran off the screen.
	var quickest := KNOWN_GROUND_LIMIT / (GameState.reach * shove)
	pace = lerpf(
		pace, maxf(minf(pace * KNOWN_GROUND_PACE, quickest), pace),
		known_ground()
	)
	return pace * shove


## 1 well below his record, 0 at it and above.
func known_ground() -> float:
	var below := GameState.best_height - GameState.altitude()
	var fade := minf(KNOWN_GROUND_FADE, GameState.best_height / 3.0)
	return clampf(below / maxf(fade, 0.5), 0.0, 1.0)


## What this stretch of mountain does to the bar, as a multiple.
func ground_drain() -> float:
	return lerpf(
		pow(ZoneManager.effort_at_height(GameState.altitude()), THIN_AIR_DRAIN),
		KNOWN_GROUND_DRAIN * GameState.known_ground_drain_mult,
		known_ground()
	)


func _update_stamina(delta: float) -> void:
	var before := _stamina
	# A bigger bar bought part-way up comes with what is in the extra bit.
	# Otherwise buying one made the bar drop.
	if GameState.stamina_max > _bar_size and not _exhausted:
		_stamina += GameState.stamina_max - _bar_size
	_bar_size = GameState.stamina_max
	if fresh_for > 0.0:
		fresh_for -= delta
	elif _pushing:
		_stamina -= stamina_drain * GameState.stamina_drain_mult * delta \
			* (SHOVE_DRAIN if _shoving else 1.0) \
			* (GameState.low_stamina_drain_mult if stamina_ratio() < 0.5 else 1.0) \
			* ground_drain()
		if _stamina <= 0.0:
			_stamina = 0.0
			_collapse()
		else:
			_maybe_micro_slip(delta)
	# It never refills. The next climb starts with a full one.

	if not is_equal_approx(before, _stamina):
		EventBus.stamina_changed.emit(_stamina, GameState.stamina_max)
	GameState.stamina_left = stamina_ratio()


## Stamina gone, and with it the boulder: GameWorld ends the climb on seeing
## is_exhausted(). Unless Second Wind saves you.
func _collapse() -> void:
	if _try_second_wind():
		return
	_exhausted = true
	_pushing = false
	GameState.note_slip()
	_begin_slip(1.0 * GameState.total_slip_severity())


## Second Wind (Endurance) refills the bar instead of dropping the rock, at
## most once per run. Rolled at the moment of collapse rather than at run
## start so the player sees it happen, which is the whole point of it.
func _try_second_wind() -> bool:
	if _second_wind_used or GameState.second_wind_chance <= 0.0:
		return false
	if randf() >= GameState.second_wind_chance:
		return false
	_second_wind_used = true
	_stamina = GameState.stamina_max
	GameState.bump("second_winds")
	EventBus.second_wind_triggered.emit()
	EventBus.screen_flash_requested.emit(Color(0.65, 1.0, 0.7, 0.22), 0.35)
	return true


## Running on empty, the grip starts failing before it fails completely.
## Grip upgrades reduce this directly through GameState.slip_resistance.
func _maybe_micro_slip(delta: float) -> void:
	var ratio := stamina_ratio()
	if ratio >= danger_ratio():
		return
	var surface_mult := 1.0
	if boulder != null and boulder.surface() == "ice":
		surface_mult = ice_slip_multiplier
	var danger := 1.0 - (ratio / danger_ratio())
	var chance := slip_chance_per_second \
		* (1.0 - clampf(GameState.slip_resistance, 0.0, 0.9)) \
		* surface_mult * GameState.event_slip_scale * danger * delta
	if randf() < chance:
		_begin_slip(randf_range(0.3, 0.65) * GameState.total_slip_severity())
		_pushing = false
		GameState.note_slip()


func _begin_slip(severity: float) -> void:
	if boulder == null:
		return
	# The rock gets away from you: it keeps whatever speed it had, minus the
	# momentum you were lending it, and you spend a moment recovering.
	boulder.slip(severity * 2.2)
	_slip_timer = maxf(_slip_timer, 0.35 + severity * 0.5)
	EventBus.boulder_slipped.emit(severity)
