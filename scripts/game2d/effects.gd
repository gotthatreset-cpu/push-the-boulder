class_name Effects
extends Node2D
## The little animations: grit off the stone, breath in the cold, a sparkle
## when something is bought.
##
## PURELY SOMETHING TO LOOK AT, like WeatherView. It listens and draws; nothing
## in the game waits for it or reads it.
##
## Every emitter is made once, in setup(), and restarted: a burst costs no node
## and no allocation. CPUParticles2D and not GPUParticles2D, because the desktop
## build and older phones run the Compatibility renderer.
##
## It sits behind the climber in the tree, so nothing here can ever cover him.
## The boulder's own trail, the one the Trail cosmetic colours, is GameWorld's.

const PUFF: Texture2D = preload("res://assets/effects/puff.png")
const PUFF_2: Texture2D = preload("res://assets/effects/puff_2.png")
const SPARKLE: Texture2D = preload("res://assets/effects/sparkle.png")
const GLINT: Texture2D = preload("res://assets/effects/glint.png")

## Cold enough to see his breath.
const COLD: Array[String] = ["snowline", "glacier", "storm"]
const SNOWY: Array[String] = ["snowline", "glacier", "storm"]
## Rolling slower than this kicks nothing up, in m/s; faster than the second
## and it throws a cloud.
const GRIT_FROM := 0.25
const CLOUD_FROM := 2.2
## Below this share of the bar he is sweating.
const SWEAT_BELOW := 0.35
## The same burst asked for again within this long is one burst. Buying ten
## levels at once is one sparkle, not ten on top of each other.
const AGAIN_AFTER_MSEC := 140

const STONE := Color(0.55, 0.51, 0.47)
const MUD := Color(0.33, 0.25, 0.17)
const ICE := Color(0.86, 0.96, 1.0)
const SNOW := Color(0.97, 0.98, 1.0)
const GOLD := Color(1.0, 0.82, 0.42)
const STARDUST := Color(0.82, 0.76, 1.0)
const FRESH := Color(0.70, 1.0, 0.74)

var slope: Slope
var boulder: Boulder2D
var climber: Climber

## name -> the emitters that take turns at it. More than one where it can be
## asked for again while the last is still in the air.
var _bursts: Dictionary = {}
var _turn: Dictionary = {}
var _last: Dictionary = {}
var _emitters: Array[CPUParticles2D] = []
var _counts: Array[int] = []
## Bursts that go along with the stone instead of being left behind by it.
var _on_stone: Array[CPUParticles2D] = []

# --- the ones that run for as long as something is going on ---
var _grit: CPUParticles2D
var _cloud: CPUParticles2D
var _splash: CPUParticles2D
var _chips: CPUParticles2D
var _sweat: CPUParticles2D

var _zone_id: String = "meadow"
var _ground := Color(0.36, 0.42, 0.26)
var _stamina: float = 1.0
var _until_breath: float = 1.0
## He has just become a Legend, and celebrates once he is back at the bottom.
var _new_legend: bool = false


func setup(new_slope: Slope, new_boulder: Boulder2D, new_climber: Climber) -> void:
	slope = new_slope
	boulder = new_boulder
	climber = new_climber


func _ready() -> void:
	_build()
	_apply_quality()
	_on_zone_changed(ZoneManager.current_index, "")
	EventBus.zone_changed.connect(_on_zone_changed)
	EventBus.stamina_changed.connect(_on_stamina_changed)
	EventBus.boulder_impact.connect(_on_impact)
	EventBus.boulder_slipped.connect(_on_slipped)
	EventBus.hazard_triggered.connect(_on_hazard)
	EventBus.upgrade_purchased.connect(_on_upgrade)
	EventBus.milestone_reached.connect(_on_milestone)
	EventBus.camp_unlocked.connect(_on_camp)
	EventBus.cache_found.connect(_on_cache)
	EventBus.second_wind_triggered.connect(_on_second_wind)
	EventBus.summit_reached.connect(_on_summit)
	EventBus.became_legend.connect(_on_legend)
	EventBus.run_started.connect(_on_run_started)
	EventBus.run_ended.connect(_on_run_ended)
	Settings.changed.connect(_apply_quality)


func _exit_tree() -> void:
	for pair: Array in [
		[EventBus.zone_changed, _on_zone_changed],
		[EventBus.stamina_changed, _on_stamina_changed],
		[EventBus.boulder_impact, _on_impact],
		[EventBus.boulder_slipped, _on_slipped],
		[EventBus.hazard_triggered, _on_hazard],
		[EventBus.upgrade_purchased, _on_upgrade],
		[EventBus.milestone_reached, _on_milestone],
		[EventBus.camp_unlocked, _on_camp],
		[EventBus.cache_found, _on_cache],
		[EventBus.second_wind_triggered, _on_second_wind],
		[EventBus.summit_reached, _on_summit],
		[EventBus.became_legend, _on_legend],
		[EventBus.run_started, _on_run_started],
		[EventBus.run_ended, _on_run_ended],
		[Settings.changed, _apply_quality],
	]:
		var event: Signal = pair[0]
		if event.is_connected(pair[1]):
			event.disconnect(pair[1])


# ------------------------------------------------------------------ building

func _build() -> void:
	# Sizes are in world pixels, 48 to the metre; _emitter divides them by the
	# width of the picture.
	_grit = _emitter("Grit", null, 14, 0.55, Vector2(2.5, 5.0))
	_throw(_grit, 34.0, Vector2(50, 125), 300.0)
	_cloud = _emitter("Cloud", PUFF_2, 16, 0.9, Vector2(40, 78))
	_throw(_cloud, 24.0, Vector2(18, 60), -14.0)
	_grow(_cloud)
	_splash = _emitter("Splash", null, 22, 0.6, Vector2(3.0, 7.0))
	_throw(_splash, 30.0, Vector2(70, 135), 420.0)
	_splash.color = MUD
	_chips = _emitter("Chips", GLINT, 16, 0.55, Vector2(9, 22))
	_throw(_chips, 34.0, Vector2(70, 150), 340.0)
	_chips.color = ICE
	_sweat = _emitter("Sweat", null, 5, 0.7, Vector2(2.4, 4.0))
	_throw(_sweat, 34.0, Vector2(26, 52), 190.0)
	_sweat.local_coords = true
	_sweat.direction = Vector2(-0.7, -1.0)
	_sweat.color = Color(0.72, 0.88, 1.0, 0.95)

	var puff := _burst("puff", 2, PUFF, 14, 1.0, Vector2(48, 96))
	for one: CPUParticles2D in puff:
		_throw(one, 70.0, Vector2(18, 66), -16.0)
		_grow(one)
		one.emission_sphere_radius = 34.0
	for one: CPUParticles2D in _burst("shards", 2, null, 18, 0.75, Vector2(3.5, 8.0)):
		_throw(one, 70.0, Vector2(70, 190), 380.0)
	for one: CPUParticles2D in _burst("skid", 2, null, 14, 0.6, Vector2(3.0, 6.5)):
		_throw(one, 26.0, Vector2(50, 140), 300.0)
	for one: CPUParticles2D in _burst("breath", 2, PUFF, 7, 1.4, Vector2(15, 30)):
		_throw(one, 14.0, Vector2(12, 26), -12.0)
		_grow(one)
		one.explosiveness = 0.55
		one.emission_sphere_radius = 1.5
		one.local_coords = true
		one.color = Color.WHITE
	for one: CPUParticles2D in _burst("bought", 3, SPARKLE, 14, 0.85, Vector2(20, 46)):
		_ring(one, 66.0)
		_throw(one, 180.0, Vector2(6, 26), -40.0)
		one.local_coords = true
		_on_stone.append(one)
		one.explosiveness = 0.75
	for one: CPUParticles2D in _burst("warm", 2, GLINT, 24, 1.2, Vector2(14, 34)):
		_ring(one, 60.0)
		_throw(one, 60.0, Vector2(40, 120), 60.0)
		one.local_coords = true
		_on_stone.append(one)
		one.color = GOLD
	for one: CPUParticles2D in _burst("stardust", 2, SPARKLE, 18, 1.1, Vector2(12, 34)):
		_throw(one, 75.0, Vector2(36, 130), 90.0)
		one.color = STARDUST
	for one: CPUParticles2D in _burst("second_wind", 1, GLINT, 16, 1.0, Vector2(12, 28)):
		_throw(one, 24.0, Vector2(40, 90), -50.0)
		one.emission_sphere_radius = 20.0
		one.local_coords = true
		one.color = FRESH
	# Flat squares of paper, which is what the rest of the game is cut from.
	for one: CPUParticles2D in _burst("confetti", 3, null, 34, 3.0, Vector2(5, 9)):
		_throw(one, 38.0, Vector2(170, 330), 170.0)
		one.explosiveness = 0.9
		one.damping_min = 40.0
		one.damping_max = 70.0
		one.angular_velocity_min = -420.0
		one.angular_velocity_max = 420.0
		one.emission_sphere_radius = 12.0
		var paper := Gradient.new()
		paper.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
		paper.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
		paper.colors = PackedColorArray([
			Color(0.96, 0.78, 0.36), Color(0.90, 0.45, 0.34),
			Color(0.52, 0.72, 0.92), Color(0.62, 0.82, 0.50),
			Color(0.97, 0.95, 0.90),
		])
		one.color_initial_ramp = paper


func _emitter(
	label: String, picture: Texture2D, count: int, seconds: float, size: Vector2
) -> CPUParticles2D:
	var made := CPUParticles2D.new()
	made.name = label
	made.emitting = false
	made.local_coords = false
	made.texture = picture
	made.amount = count
	made.lifetime = seconds
	made.lifetime_randomness = 0.35
	made.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	made.emission_sphere_radius = 6.0
	# With no picture a particle is one pixel, so its size is its scale.
	var width := float(picture.get_width()) if picture != null else 1.0
	made.scale_amount_min = size.x / width
	made.scale_amount_max = size.y / width
	made.angle_min = -180.0
	made.angle_max = 180.0
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	fade.colors = PackedColorArray([
		Color.WHITE, Color(1.0, 1.0, 1.0, 0.8), Color(1.0, 1.0, 1.0, 0.0),
	])
	made.color_ramp = fade
	add_child(made)
	_emitters.append(made)
	_counts.append(count)
	return made


func _burst(
	label: String, how_many: int, picture: Texture2D, count: int,
	seconds: float, size: Vector2
) -> Array[CPUParticles2D]:
	var made: Array[CPUParticles2D] = []
	for i in how_many:
		var one := _emitter("%s%d" % [label.to_pascal_case(), i],
			picture, count, seconds, size)
		one.one_shot = true
		one.explosiveness = 1.0
		made.append(one)
	_bursts[label] = made
	_turn[label] = 0
	_last[label] = -AGAIN_AFTER_MSEC
	return made


func _throw(one: CPUParticles2D, spread: float, speed: Vector2, fall: float) -> void:
	one.direction = Vector2.UP
	one.spread = spread
	one.initial_velocity_min = speed.x
	one.initial_velocity_max = speed.y
	one.gravity = Vector2(0.0, fall)


## Smoke swells as it thins out, and slows down.
func _grow(one: CPUParticles2D) -> void:
	var swell := Curve.new()
	swell.add_point(Vector2(0.0, 0.45))
	swell.add_point(Vector2(1.0, 1.0))
	one.scale_amount_curve = swell
	one.damping_min = 18.0
	one.damping_max = 34.0


## Off the rim of the stone rather than out of the middle of it.
func _ring(one: CPUParticles2D, radius: float) -> void:
	one.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE_SURFACE
	one.emission_sphere_radius = radius


## Fewer of everything on a low setting. Assigning `amount` clears what is in
## the air, so only where it really changes.
func _apply_quality() -> void:
	for i in _emitters.size():
		var wanted := maxi(roundi(_counts[i] * Settings.detail()), 2)
		if _emitters[i].amount != wanted:
			_emitters[i].amount = wanted


# ------------------------------------------------------------------- playing

## Set one off at `at`, in world pixels. `colour` clear keeps its own.
func play(label: String, at: Vector2, colour := Color(0, 0, 0, 0)) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_last[label]) < AGAIN_AFTER_MSEC:
		return
	_last[label] = now
	_fire(label, at, colour)


func _fire(label: String, at: Vector2, colour := Color(0, 0, 0, 0)) -> void:
	var those: Array[CPUParticles2D] = _bursts[label]
	var one := those[int(_turn[label]) % those.size()]
	_turn[label] = int(_turn[label]) + 1
	one.position = at
	if colour.a > 0.0:
		one.color = colour
	one.restart()
	one.emitting = true


func _process(delta: float) -> void:
	if boulder == null or climber == null or slope == null:
		return
	_follow_the_stone()
	_follow_him(delta)


func _follow_the_stone() -> void:
	for one: CPUParticles2D in _on_stone:
		one.position = boulder.position
	var speed := absf(boulder.velocity)
	var rolling := speed > GRIT_FROM
	var surface := boulder.surface()
	_grit.emitting = rolling and surface == "rock"
	_cloud.emitting = speed > CLOUD_FROM and surface == "rock"
	_splash.emitting = rolling and surface == "mud"
	_chips.emitting = rolling and surface == "ice"
	if not rolling:
		return

	# Thrown out from behind, whichever way it is going.
	var up_hill := slope.up_hill_at(boulder.distance)
	var behind := -signf(boulder.velocity)
	var away := Vector2(up_hill.x, -up_hill.y) * behind
	var kicked := (away + Vector2.UP * 0.75).normalized()
	var at := Slope.to_pixels(
		slope.point_at_distance(boulder.distance + behind * boulder.radius * 0.22)
	) + Vector2.UP * 3.0
	var harder := clampf(speed / 4.0, 0.35, 1.5)
	for one: CPUParticles2D in [_grit, _cloud, _splash, _chips]:
		one.position = at
		one.direction = kicked
		one.speed_scale = 0.8 + harder * 0.35


func _follow_him(delta: float) -> void:
	var fresh: Array[CPUParticles2D] = _bursts["second_wind"]
	fresh[0].position = climber.position + Vector2(0.0, -40.0)
	var head := _head()
	# The sweat is his; the cold is the zone's.
	_sweat.position = head + Vector2(-6.0, -6.0).rotated(climber.rotation)
	_sweat.emitting = GameState.run_active and not climber.slipping \
		and climber.effort > 0.0 and _stamina < SWEAT_BELOW

	var breaths: Array[CPUParticles2D] = _bursts["breath"]
	for one: CPUParticles2D in breaths:
		one.position = _mouth()
		one.direction = Vector2(1.0, -0.6).rotated(climber.rotation)

	if _zone_id not in COLD:
		return
	_until_breath -= delta
	if _until_breath > 0.0:
		return
	# Quicker the more tired he is, as the sound of it is.
	_until_breath = lerpf(1.1, 2.6, _stamina)
	_fire("breath", _mouth())


func _mouth() -> Vector2:
	return _head() + Vector2(9.0, 1.0).rotated(climber.rotation)


func _head() -> Vector2:
	var head := Climber.head_at(climber.body_height, climber._lean)
	return climber.position + (
		Vector2(head.x, -head.y) * Slope.PIXELS_PER_METRE
	).rotated(climber.rotation)


## Where the stone touches the hill.
func _contact() -> Vector2:
	return Slope.to_pixels(slope.point_at_distance(boulder.distance))


## The ground, broken up and in the air: paler than it is lying down.
func _dust() -> Color:
	return SNOW if _zone_id in SNOWY else _ground.lerp(Color(0.80, 0.76, 0.70), 0.45)


# ----------------------------------------------------------------- listeners

func _on_zone_changed(index: int, _zone_name: String) -> void:
	var zone := ZoneManager.zone(index)
	_zone_id = String(zone.get("id", "meadow"))
	var raw := String(zone.get("ground_colour", ""))
	if Color.html_is_valid(raw):
		_ground = Color.html(raw)
	var dust := _dust()
	_grit.color = dust
	_cloud.color = Color(dust, 0.95)


func _on_stamina_changed(current: float, maximum: float) -> void:
	_stamina = clampf(current / maxf(maximum, 0.001), 0.0, 1.0)


func _on_impact(_speed: float, _at: Vector2) -> void:
	if boulder == null:
		return
	# The first thing it hits that is not loose is the foot of the hill.
	if boulder.distance <= 0.01:
		play("puff", _contact(), _dust())
		play("shards", _contact(), _dust())


func _on_hazard(what: String, at: Vector2) -> void:
	match what:
		"rolling_rock":
			play("shards", at, STONE)
			play("puff", at, _dust())
		"lightning":
			play("shards", _contact(), Color(1.0, 0.95, 0.75))
			play("puff", _contact(), Color(0.45, 0.43, 0.45, 0.6))


func _on_slipped(_severity: float) -> void:
	if boulder == null:
		return
	var up_hill := slope.up_hill_at(boulder.distance)
	var down := Vector2(-up_hill.x, up_hill.y)
	var those: Array[CPUParticles2D] = _bursts["skid"]
	for one: CPUParticles2D in those:
		one.direction = (down + Vector2.UP * 0.8).normalized()
	play("skid", climber.position, _dust())


func _on_upgrade(id: String, _level: int) -> void:
	if boulder == null:
		return
	var tree := String(UpgradeManager.definition(id).get("tree", ""))
	var colour := GOLD
	for entry: Dictionary in UpgradeManager.trees:
		var raw := String(entry.get("colour", ""))
		if String(entry.get("id", "")) == tree and Color.html_is_valid(raw):
			colour = Color.html(raw).lerp(Color.WHITE, 0.45)
	play("bought", boulder.position, colour)


func _on_milestone(_height: float) -> void:
	if boulder != null:
		play("warm", boulder.position)


func _on_camp(_index: int, _camp_name: String) -> void:
	if boulder != null:
		play("warm", boulder.position)


func _on_cache(_amount: int, at: Vector2) -> void:
	play("stardust", at)


func _on_second_wind() -> void:
	if climber != null:
		play("second_wind", climber.position + Vector2(0.0, -40.0))


func _on_summit(_altitude: float) -> void:
	_celebrate()


func _on_legend(_count: int, _points: int) -> void:
	_new_legend = true


func _on_run_started() -> void:
	_until_breath = 1.0
	if _new_legend:
		_new_legend = false
		_celebrate.call_deferred()


func _on_run_ended(_peak: float, _grit_earned: float) -> void:
	if GameState.at_summit or boulder == null:
		return
	play("puff", _contact(), _dust())


## Three handfuls of paper from behind the stone, fanned out.
func _celebrate() -> void:
	if boulder == null:
		return
	var those: Array[CPUParticles2D] = _bursts["confetti"]
	for i in those.size():
		var one := those[i]
		one.direction = Vector2.UP.rotated(float(i - 1) * 0.55)
		_fire("confetti", boulder.position + Vector2(float(i - 1) * 30.0, -30.0))
	play("warm", boulder.position)
