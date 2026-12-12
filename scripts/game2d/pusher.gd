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
@export var stamina_drain: float = 6.5
@export var stamina_regen: float = 18.0

@export_group("Auto push")
## The climber pushes on his own. Holding the key still works and is additive
## in the sense that it overrides a rest, so a player who wants to be involved
## can be.
@export var auto_push: bool = true
## Stop pushing and catch your breath once stamina falls this low.
##
## MUST STAY ABOVE slip_danger_ratio (0.18). Below it, micro-slips begin, and
## an auto-pusher that drives itself into the slip band would spend the whole
## run dropping the rock. Resting at 0.22 means the automatic climber never
## causes its own slips - ice and hazards still do.
##
## Both are the starting values. Upgrades lower the two together, through
## danger_ratio() and rest_ratio().
@export var auto_rest_ratio: float = 0.22
## Push again once stamina has come back this far.
##
## Not 1.0: waiting for a completely full bar wastes the top of the regen
## curve and makes the climb visibly stop-start.
@export var auto_resume_ratio: float = 0.82
## Below this ratio of the bar, random micro-slips start.
@export var slip_danger_ratio: float = 0.18
## Chance per second of a micro-slip at zero stamina, before Grip upgrades.
@export var slip_chance_per_second: float = 0.6
@export var ice_slip_multiplier: float = 2.6

## Holding the button is a harder shove: this much more force, for this much
## more stamina.
##
## It used only to override his rests, and a thumb left on the screen ran him
## into the ground again and again: in a simulated playthrough, holding took
## half as long again to reach the top as not touching the game. Now it is worth
## doing, for as long as you let go before he tires.
const SHOVE_FORCE := 1.25
const SHOVE_DRAIN := 1.25

var boulder: Boulder2D = null

var _shoving: bool = false
var _stamina: float = 100.0
var _pushing: bool = false
var _was_pushing: bool = false
var _exhausted: bool = false
var _second_wind_used: bool = false
## Seconds left of having lost the rock.
var _slip_timer: float = 0.0
## The auto-pusher is catching its breath. Hysteresis state: without it the
## decision would flip every frame at the threshold.
var _auto_resting: bool = false


func _ready() -> void:
	# AudioManager finds whoever is pushing by group, for breathing and
	# grunts. It was the Player in three dimensions; it is this now.
	add_to_group("player")


func reset() -> void:
	_stamina = GameState.stamina_max
	_pushing = false
	_was_pushing = false
	_exhausted = false
	_second_wind_used = false
	_slip_timer = 0.0
	_auto_resting = false
	EventBus.stamina_changed.emit(_stamina, GameState.stamina_max)


func stamina_ratio() -> float:
	return clampf(_stamina / maxf(GameState.stamina_max, 0.001), 0.0, 1.0)


func is_pushing() -> bool:
	return _pushing


## Share of stamina below which the hands start to slip, upgrades included.
func danger_ratio() -> float:
	return slip_danger_ratio * GameState.slip_danger_mult


## Where he stops to rest on his own: always the same margin above the danger.
## Without this a lower danger line would change nothing in normal play, since
## he never climbs far enough down the bar on his own to reach it.
func rest_ratio() -> float:
	return danger_ratio() + (auto_rest_ratio - slip_danger_ratio)


func is_slipping() -> bool:
	return _slip_timer > 0.0


func is_exhausted() -> bool:
	return _exhausted


## Deliberately catching its breath, as opposed to having collapsed. The HUD
## tells the player these apart: one is the plan working, the other is not.
func is_resting() -> bool:
	return _auto_resting and not _exhausted and _slip_timer <= 0.0


## One step of the push. `wants_push` is the player holding the button; the
## auto-pusher decides on its own on top of that.
## Returns the force in newtons to apply along the hill.
func step(delta: float, wants_push: bool) -> float:
	if _slip_timer > 0.0:
		_slip_timer -= delta

	_shoving = wants_push
	var wants := _auto_decide() or wants_push

	_pushing = wants and not _exhausted and _stamina > 0.0 \
		and _slip_timer <= 0.0 and boulder != null

	var force := 0.0
	if _pushing:
		force = _push_force()

	# Helpers and a tailwind are not your arms and do not get tired, so they
	# apply while you rest. This is what makes the game idle rather than a
	# stop-start sawtooth, and it is what the Helpers tree always said it did:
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
		"resting": is_resting(),
		"exhausted": _exhausted,
		"slipping": is_slipping(),
		"stamina_ratio": stamina_ratio(),
		"force_factor": _force_factor(),
		"speed_factor": _speed_factor(),
		"boulder_speed": boulder.velocity if boulder != null else 0.0,
	}


## Whether the automatic climber wants to be pushing this frame.
##
## Hysteresis, not a threshold: a single cut-off would flip every frame while
## stamina hovered on it, and the push state signal is edge-triggered, so the
## HUD and the climber's animation would strobe.
func _auto_decide() -> bool:
	if not auto_push:
		return false
	# Nothing to push between runs. A held key still gets through, because
	# that path does not come through here.
	if not GameState.run_active:
		return false
	var ratio := stamina_ratio()
	if _auto_resting:
		if ratio >= auto_resume_ratio:
			_auto_resting = false
	elif ratio <= rest_ratio():
		_auto_resting = true
	return not _auto_resting


## Your own arms. Gated by stamina, and therefore by the rest cycle.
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
	return clampf(remap(ratio, 0.0, 0.45, 0.4, 1.0), 0.4, 1.0)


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
	return clampf(
		inverse_lerp(
			# Longer arms stay on the rock for more of its roll. This was a
			# fixed 1.15, which is where GameState.reach starts.
			GameState.push_walk_speed * GameState.reach,
			GameState.push_walk_speed * 0.55,
			boulder.velocity
		),
		0.0, 1.0
	)


func _update_stamina(delta: float) -> void:
	var before := _stamina
	if _pushing:
		_stamina -= stamina_drain * GameState.stamina_drain_mult * delta \
			* (SHOVE_DRAIN if _shoving else 1.0)
		if _stamina <= 0.0:
			_stamina = 0.0
			_collapse()
		else:
			_maybe_micro_slip(delta)
	else:
		_stamina = minf(
			_stamina + stamina_regen * GameState.stamina_regen_mult * delta,
			GameState.stamina_max
		)
		if _exhausted and stamina_ratio() >= GameState.regain_grip_at:
			_exhausted = false

	if not is_equal_approx(before, _stamina):
		EventBus.stamina_changed.emit(_stamina, GameState.stamina_max)


## Stamina gone: the hands come off completely - unless Second Wind saves you.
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
