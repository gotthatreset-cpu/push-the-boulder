class_name GameWorld
extends Node2D
## The game, in two dimensions.
##
## Owns the hill, the rock, the climber and the run lifecycle. This is the 2D
## replacement for Mountain + Boulder + Player + CameraRig + RunController +
## SkyRig + ZoneVisuals, and it is about a fifth of their combined size,
## because most of what those did was fight three dimensions.
##
## The run lifecycle is kept exactly: place the rock at the selected camp,
## start the run, report height, notice when the rock gets away, award Grit,
## go again after a pause.

signal run_summary(peak_height: float, grit_earned: float)

@export_group("Placement")
## Minimum distance up the hill the rock starts. Far enough that there is real
## ground to lose when it slips, rather than instantly bottoming out.
##
## This is a FLOOR, not the position: the run begins at whichever checkpoint
## camp is selected, and only the bottom camp falls back to this.
@export var boulder_start_distance: float = 12.0
## Start from the selected camp. Off means always start at the floor above,
## which is what the early-stage tests assume.
@export var use_camps: bool = true
## How far down-hill of the rock's NEAR FACE the climber's feet stand, in
## metres.
##
## THIS MUST BE INSIDE ARM'S REACH, and working out what that means was
## wrong for a long time.
##
## It was 0.52, from reasoning that a 1.78 m figure has 0.59 m of arm and a
## shoulder about 0.1 m forward of his feet, so nothing past ~0.65 m can be
## touched. The 0.1 m is the FIXED anchor Climber._local_hand_target used to
## clamp against - not where the shoulder actually is. Leaning into a shove
## carries the real shoulder out to about 0.52 m, so he had half a metre
## more reach than the number assumed, and standing him at 0.52 m jammed his
## shoulder against the stone with his hands tucked under his chin. He was
## pushing the boulder with his upper body.
##
## With the clamp fixed to measure from the leaning shoulder, 1.0 m put his
## hands out in front with the arms nearly straight. That was right in
## principle and still a few centimetres short in practice: at full stretch
## the hands reached the nominal sphere but not the DRAWN rock, whose lumpy
## silhouette dips inside it. Measured gap, 0.11 m.
##
## 0.85 m closes it and leaves the arms a little bend instead of locking
## them straight, which looks like bracing rather than reaching.
@export var climber_back_off: float = 0.85

@export_group("Flow")
@export var restart_delay: float = 2.2
@export var auto_restart: bool = true

@export_group("Camera")
## Metres of the hill to keep in view vertically.
@export var camera_view_metres: float = 13.0
## The same on an upright phone, where that axis is the width. Closer in, so
## the figure is a size you can see on a screen a few centimetres across.
@export var camera_view_metres_portrait: float = 10.0
@export var camera_smoothing: float = 5.0
## How far ahead of the rock the camera leads, in metres.
@export var camera_lead: float = 2.2

var slope: Slope
var terrain: TerrainView
var sky: SkyView
var weather: WeatherView
var landmarks: Landmarks
var crew: HelperCrew
var wildlife: Wildlife
var boulder: Boulder2D
var climber: Climber
var pusher: Pusher
var hazards: HazardField
var camera: Camera2D
var trail: CPUParticles2D
var effects: Effects
var shadows: CastShadows
var powers: HeroPowers

## The rock's height on the hill when this run began.
##
## SEPARATE FROM GameState.run_start_altitude ON PURPOSE. That one is the
## altitude the run CLAIMS to start at, and camps - and one playtest - move it
## to begin a run part-way up the mountain without moving the hill. If the
## climb were measured against it, moving it would cancel itself out and the
## rock would never appear to cross a zone boundary.
var _run_origin_height: float = 0.0
var _restarting: bool = false
var _rolling_away: bool = false
var _shake: float = 0.0
## How much of the camera's lag behind a moving boulder is made up.
const CAMERA_CATCH_UP := 0.72
var _camera_at: Vector2 = Vector2.ZERO


func _ready() -> void:
	add_to_group("run_controller")

	slope = Slope.new()
	slope.name = "Slope"
	add_child(slope)

	# Sky first, on its own layer behind everything.
	var sky_layer := CanvasLayer.new()
	sky_layer.name = "SkyLayer"
	sky_layer.layer = -10
	add_child(sky_layer)
	sky = SkyView.new()
	sky.name = "Sky"
	sky_layer.add_child(sky)

	terrain = TerrainView.new()
	terrain.name = "Terrain"
	terrain.setup(slope)
	add_child(terrain)

	landmarks = Landmarks.new()
	landmarks.name = "Landmarks"
	landmarks.slope = slope
	add_child(landmarks)

	_build_trail()

	boulder = Boulder2D.new()
	boulder.name = "Boulder"
	boulder.setup(slope)
	shadows = CastShadows.new()
	shadows.name = "Shadows"
	add_child(shadows)  # on the ground, under everybody
	wildlife = Wildlife.new()
	wildlife.name = "Wildlife"
	wildlife.setup(slope)
	wildlife.boulder = boulder
	add_child(wildlife)  # behind everybody
	crew = HelperCrew.new()
	crew.name = "Helpers"
	crew.setup(slope, boulder)
	add_child(crew)  # behind the rock
	add_child(boulder)
	add_child(crew.front)  # on it

	climber = Climber.new()
	climber.name = "Climber"
	climber.setup(slope)
	shadows.setup(slope, boulder, climber, crew)
	effects = Effects.new()
	effects.name = "Effects"
	effects.setup(slope, boulder, climber)
	add_child(effects)  # in front of the rock, behind him
	add_child(climber)

	hazards = HazardField.new()
	hazards.name = "Hazards"
	hazards.setup(slope)
	add_child(hazards)
	terrain.hazards = hazards

	pusher = Pusher.new()
	pusher.name = "Pusher"
	pusher.boulder = boulder
	add_child(pusher)

	powers = HeroPowers.new()
	powers.name = "Powers"
	powers.setup(slope, boulder, pusher)
	add_child(powers)
	move_child(powers, boulder.get_index())  # its trail is behind the rock

	# In front of the hill, behind the HUD, which sits on layer 1 and up.
	var weather_layer := CanvasLayer.new()
	weather_layer.name = "WeatherLayer"
	weather_layer.layer = 0
	add_child(weather_layer)
	weather = WeatherView.new()
	weather.name = "Weather"
	weather_layer.add_child(weather)

	camera = Camera2D.new()
	camera.name = "Camera"
	camera.enabled = true
	add_child(camera)

	boulder.rolled_back.connect(_on_rolled_back)
	EventBus.run_ended.connect(_on_run_ended)
	EventBus.zone_changed.connect(_on_zone_changed)
	EventBus.camera_shake_requested.connect(_on_shake)
	EventBus.cosmetic_equipped.connect(_on_cosmetic_equipped)
	EventBus.became_legend.connect(_on_became_legend)
	EventBus.camp_selected.connect(_on_camp_selected)
	BoulderCatalog.boulder_changed.connect(_on_boulder_changed)

	_apply_zone_palette(ZoneManager.index_at_height(0.0))
	begin_run()


func _exit_tree() -> void:
	if EventBus.run_ended.is_connected(_on_run_ended):
		EventBus.run_ended.disconnect(_on_run_ended)
	if EventBus.zone_changed.is_connected(_on_zone_changed):
		EventBus.zone_changed.disconnect(_on_zone_changed)
	if EventBus.cosmetic_equipped.is_connected(_on_cosmetic_equipped):
		EventBus.cosmetic_equipped.disconnect(_on_cosmetic_equipped)
	if EventBus.became_legend.is_connected(_on_became_legend):
		EventBus.became_legend.disconnect(_on_became_legend)
	if EventBus.camp_selected.is_connected(_on_camp_selected):
		EventBus.camp_selected.disconnect(_on_camp_selected)
	if BoulderCatalog.boulder_changed.is_connected(_on_boulder_changed):
		BoulderCatalog.boulder_changed.disconnect(_on_boulder_changed)
	if EventBus.camera_shake_requested.is_connected(_on_shake):
		EventBus.camera_shake_requested.disconnect(_on_shake)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart_run") and not GameState.cutscene:
		begin_run()


## These three are chosen in the shop, which pauses the world, and each needs
## a new run to mean anything. They used to wait for the boulder to get away or
## for the R key. A phone has no R key, and a good climber keeps his boulder:
## a camp never changed, and becoming a Legend left the mountain standing still.
##
## Deferred so the shop finishes its own business first.
func _on_became_legend(_count: int, _points: int) -> void:
	begin_run.call_deferred()


func _on_camp_selected(_index: int) -> void:
	_finish_run()
	begin_run.call_deferred()


## The new rock starts where the old one was, so trying one costs nothing.
func _on_boulder_changed(_id: String) -> void:
	var here := GameState.altitude()
	if GameState.run_active:
		GameState.resume_altitude = here
		GameState.resume_stamina = pusher.stamina_ratio()
	_finish_run()
	begin_run.call_deferred()


## Settle up for a run that is being replaced rather than lost.
func _finish_run() -> void:
	if GameState.run_active:
		GameState.settle_climb(_boulder_world_position())


func begin_run() -> void:
	_restarting = false
	_rolling_away = false
	slope.refresh_now()

	# The rock type can change between runs, so it is applied before the rock
	# is placed - its radius decides where "resting on the surface" is.
	BoulderCatalog.apply_to(boulder)

	var distance := boulder_start_distance
	var bar := 1.0
	if use_camps:
		# ASK CampManager, do not recompute it. It adds a half-metre lift
		# over the camp's altitude, because a height -> distance -> height
		# round trip lands a hair BELOW the boundary and the player resumes
		# at "Glacier Camp" while the HUD says Snowline. Reimplementing this
		# lookup here is exactly how that bug came back.
		distance = CampManager.selected_distance(slope, boulder_start_distance)
		# Unless the game was closed, or the rock swapped, part-way up.
		if GameState.resume_altitude > 0.0:
			bar = GameState.resume_stamina
			distance = maxf(
				slope.distance_at_height(GameState.resume_altitude),
				boulder_start_distance
			)
	GameState.resume_altitude = 0.0
	GameState.resume_stamina = 1.0

	# Where on the hill this run begins, from the hill's own geometry. Zones
	# key off it, so it must be the real altitude rather than an assumed zero.
	_run_origin_height = slope.height_at_distance(distance)
	GameState.run_start_altitude = _run_origin_height

	hazards.clear_all()
	boulder.place_at(distance)
	boulder.freeze(false)
	climber.distance = maxf(distance - boulder.radius - climber_back_off, 0.0)
	climber.slipping = false
	climber.cheering = false
	pusher.reset(bar)
	powers.reset()

	_camera_at = _camera_target()
	GameState.start_run()


func _physics_process(delta: float) -> void:
	if GameState.ui_blocking or GameState.cutscene:
		return

	if GameState.at_summit or _rolling_away:
		_step_after_the_run(delta)
		return

	var wants := Input.is_action_pressed("push") and GameState.run_active
	# Hands on the rock: braced, unless you have slipped or run out.
	boulder.braced = GameState.run_active 		and not pusher.is_slipping() and not pusher.is_exhausted()
	if powers.is_carrying():
		powers.carry(delta)
	else:
		boulder.step(delta, pusher.step(delta, wants))
	hazards.update(boulder)

	# The climber walks behind the rock, always one radius plus a stride back.
	var wanted := boulder.distance - boulder.radius - climber_back_off
	# The smoothing trails a fast boulder by metres. Make that up, above a walk.
	wanted += maxf(boulder.velocity - 2.0, 0.0) / 12.0
	climber.distance = lerpf(
		climber.distance, maxf(wanted, 0.0),
		1.0 - exp(-12.0 * delta)
	)
	climber.effort = 0.0 if not pusher.is_pushing() \
		else clampf(pusher.stamina_ratio() * 0.4 + 0.6, 0.0, 1.0)
	climber.slipping = pusher.is_slipping() or pusher.is_exhausted()
	# Tell the climber where the rock is and let him work out his own grip.
	# This used to compute a finished hand position here, which put half of
	# one decision in each file; Climber._local_hand_target explains why that
	# went wrong and stayed wrong.
	climber.rock_centre = slope.point_at_distance(boulder.distance) \
		+ slope.normal_at(boulder.distance) * boulder.radius
	climber.rock_radius = boulder.radius
	climber.step(delta, boulder.velocity)

	if GameState.run_active:
		GameState.report_height(
			boulder.height() - _run_origin_height,
			_boulder_world_position()
		)
		GameState.tick_stuck(delta, _boulder_world_position())

	# An empty bar is the end of the climb. It does not fill again: the boulder
	# goes, and he starts from the bottom with a full one.
	if GameState.run_active and pusher.is_exhausted():
		GameState.ran_dry = true
		GameState.end_run(_boulder_world_position())

	_update_trail()
	_update_camera(delta)
	_update_sky()


## The run is over. At the top, the last few metres: over the crest and to a
## stop by the flag. Otherwise, or if asked to, all the way back down.
func _step_after_the_run(delta: float) -> void:
	var before := boulder.distance
	if _rolling_away:
		boulder.velocity -= (4.0 - absf(boulder.velocity) * 0.25) * delta
		boulder.distance = maxf(boulder.distance + boulder.velocity * delta, 0.0)
		if boulder.distance <= 0.0:
			boulder.velocity = 0.0
	else:
		var top := Landmarks.find_crest(slope) + 1.4
		boulder.velocity = clampf((top - boulder.distance) * 1.3, 0.35, 2.4)
		boulder.distance = minf(boulder.distance + boulder.velocity * delta, top)
		if boulder.distance >= top:
			boulder.velocity = 0.0
	boulder.spin += (boulder.distance - before) / boulder.radius
	boulder._sync_transform()

	if not _rolling_away:
		climber.distance = lerpf(
			climber.distance,
			maxf(boulder.distance - boulder.radius - climber_back_off, 0.0),
			1.0 - exp(-12.0 * delta)
		)
	climber.effort = 0.6 if boulder.velocity > 0.05 else 0.0
	# It is standing where it can stay. He has earned it.
	climber.cheering = GameState.at_summit and not _rolling_away \
		and is_zero_approx(boulder.velocity)
	climber.slipping = false
	climber.rock_centre = slope.point_at_distance(boulder.distance) \
		+ slope.normal_at(boulder.distance) * boulder.radius
	climber.step(delta, maxf(boulder.velocity, 0.0))
	_update_trail()
	_update_camera(delta)
	_update_sky()


## Give it a nudge. Returns once it has gone.
func roll_it_down() -> void:
	_rolling_away = true
	boulder.velocity = -0.6
	EventBus.boulder_slipped.emit(0.5)
	await get_tree().create_timer(3.4).timeout


## What the rock kicks up behind it, in the colour of the Trail cosmetic.
func _build_trail() -> void:
	trail = CPUParticles2D.new()
	trail.name = "Trail"
	trail.emitting = false
	trail.local_coords = false
	trail.amount = 28
	trail.lifetime = 1.1
	trail.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 14.0
	trail.direction = Vector2(-1.0, -0.6)
	trail.spread = 28.0
	trail.gravity = Vector2(0.0, 26.0)
	trail.initial_velocity_min = 14.0
	trail.initial_velocity_max = 46.0
	trail.scale_amount_min = 0.35
	trail.scale_amount_max = 1.0

	var puff := GradientTexture2D.new()
	puff.width = 24
	puff.height = 24
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1.0, 0.5)
	puff.gradient = Gradient.new()
	puff.gradient.set_color(0, Color.WHITE)
	puff.gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	trail.texture = puff

	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.75))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	trail.color_ramp = fade
	trail.color = Cosmetics.trail_colour()
	add_child(trail)


func _on_cosmetic_equipped(_slot: String, _id: String) -> void:
	trail.color = Cosmetics.trail_colour()


func _update_trail() -> void:
	trail.emitting = absf(boulder.velocity) > 0.12
	trail.position = Slope.to_pixels(
		slope.point_at_distance(boulder.distance - boulder.radius * 0.35)
	)


func _boulder_world_position() -> Vector2:
	return boulder.position


func _camera_target() -> Vector2:
	var ahead := boulder.distance + camera_lead
	var point := slope.point_at_distance(ahead)
	# Lift the focus a little so the rock sits in the lower half of the
	# frame, which is where the ground is.
	var lift := 2.4
	# Upright, the ending fills the top half, so look higher and let the
	# boulder and the flag stand below it.
	if GameState.at_summit and Platform.is_portrait() and not _rolling_away:
		lift = 4.8
	return Slope.to_pixels(point + slope.normal_at(ahead) * lift)


func _update_camera(delta: float) -> void:
	# Aim ahead by what the smoothing lags behind, or a fast boulder leaves the
	# frame.
	var lag := slope.up_hill_at(boulder.distance) * boulder.velocity \
		/ camera_smoothing * (1.0 if powers.is_carrying() else CAMERA_CATCH_UP)
	_camera_at = _camera_at.lerp(
		_camera_target() + Slope.to_pixels(lag), 1.0 - exp(-camera_smoothing * delta)
	)
	var offset := Vector2.ZERO
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 1.8, 0.0)
		var amount := _shake * _shake * 18.0
		offset = Vector2(randf_range(-amount, amount), randf_range(-amount, amount))
	camera.position = _camera_at + offset

	# ZOOM OFF THE SHORTER AXIS, not the height.
	#
	# Framing by height alone was fine on a 16:9 monitor and wrong on a
	# phone: in portrait a fixed 13 m of height left barely two metres of
	# hill either side of the rock, and in landscape it zoomed so far out
	# that the climber was a few pixels tall. Measuring the short axis gives
	# the same sense of scale in both, and the long axis simply shows more.
	var view := get_viewport().get_visible_rect().size
	var short_axis := minf(view.x, view.y)
	var metres := camera_view_metres
	if view.y > view.x:
		metres = camera_view_metres_portrait
	var wanted := short_axis / (metres * Slope.PIXELS_PER_METRE)
	camera.zoom = Vector2(wanted, wanted)

	terrain.focus_distance = boulder.distance
	landmarks.focus_distance = boulder.distance
	wildlife.focus_distance = boulder.distance


func _update_sky() -> void:
	sky.view_size = get_viewport().get_visible_rect().size
	sky.camera_at = _camera_at
	# Altitude, not this run's climb: starting from a high camp has to look
	# like being high up.
	sky.altitude_fraction = clampf(GameState.altitude() / 3000.0, 0.0, 1.0)
	sky.queue_redraw()
	weather.view_size = sky.view_size
	weather.camera_at = _camera_at * camera.zoom.x


func _on_shake(trauma: float) -> void:
	_shake = clampf(_shake + trauma, 0.0, 1.2)


func _on_rolled_back() -> void:
	EventBus.boulder_rolled_back.emit()
	if GameState.run_active:
		GameState.end_run(_boulder_world_position())


func _on_zone_changed(index: int, _zone_name: String) -> void:
	_apply_zone_palette(index)


## Zone colours come from data/zones.json, the same file the 3D build read.
## ONE writer: this function owns the palette and nothing else touches it.
func _apply_zone_palette(index: int) -> void:
	var zone := ZoneManager.zone(index)
	var id := String(zone.get("id", "meadow"))
	var ground := _colour(zone.get("ground_colour", ""), Color(0.36, 0.42, 0.26))

	# Loose rock is the zone's own earth pulled most of the way towards a
	# neutral stone grey. Deriving it instead of listing eight more colours in
	# zones.json keeps the hillside looking like it is made of one material:
	# a hand-picked grey would float off the snowline and sink into the
	# meadow, and someone would have to re-pick it every time a zone's ground
	# colour was tuned.
	var stone := ground.lerp(Color(0.60, 0.58, 0.55), 0.62)
	# Bare zones are strewn with rock; the green ones get the occasional one.
	# Rock is the one thing that belongs on all eight, which is the point of
	# the sheet: before it, the six zones from the cliffs up - most of the
	# game - were a flat coloured slab with nothing on them at all.
	var bare := id not in ["meadow", "forest"]

	# What is under his feet: the zone's colour is the skin on top, and the
	# inside of the mountain is soil, rock or ice by how high he is.
	var look: Dictionary = GROUND_LOOK.get(id, GROUND_LOOK["cliffs"])
	terrain.set_earth(
		bool(look["rocky"]), String(look["cover"]),
		ground.lightened(float(look["lift"])), look["grows"], float(look["share"])
	)
	var body := Color.html(String(look["body"]))
	terrain.set_palette(
		body,
		body.darkened(0.52),
		ground.lightened(0.22 + float(look["lift"])),
		ground.lightened(0.10).lerp(Color(0.35, 0.6, 0.2), 0.35),
		id in ["meadow", "forest"],
		stone,
		0.62 if bare else 0.26
	)
	# Pines: a forest of them, a few strays either side of it.
	terrain.tree_density = float({
		"meadow": 0.10, "forest": 0.85, "cliffs": 0.12,
	}.get(id, 0.0))
	terrain.foliage = ground.lerp(Color(0.16, 0.30, 0.20), 0.6)

	# The file keeps these as sky.top and sky.horizon. This asked for a
	# "sky_colour" that has never existed, got the fallback every time, and so
	# Storm Peaks and Space Ascent both had the Meadow's blue sky.
	var sky_data := zone.get("sky", {}) as Dictionary
	var sky_top := _colour(sky_data.get("top", ""), Color(0.38, 0.60, 0.86))
	var horizon := _colour(
		sky_data.get("horizon", ""), sky_top.lerp(Color(0.95, 0.96, 0.98), 0.62)
	)
	sky.set_palette(
		sky_top, horizon,
		horizon.lerp(sky_top.darkened(0.35), 0.55),
		horizon.lerp(sky_top, 0.35)
	)
	var stormy := id == "storm"
	sky.cloud_colour = Color(horizon.lerp(Color.WHITE, 0.06 if stormy else 0.78), 0.94)
	sky.cloud_share = {"forest": 0.95, "storm": 1.0, "clouds": 0.45}.get(id, 0.7)
	sky.sun = float(look["sun"])
	sky.sun_colour = Color.html(String(look["sun_colour"]))
	sky.woods = ground.lerp(Color(0.16, 0.30, 0.20), 0.5).lerp(horizon, 0.38) \
		if id in ["meadow", "forest", "cliffs"] else Color.TRANSPARENT
	sky.cloud_sea = id == "clouds"
	# In space there is no air to hold a cloud up, and the whole Earth to see.
	sky.ridges_visible = id != "space"
	sky.clouds_visible = id != "space"
	sky.in_space = id == "space"
	sky.stars_visible = id in ["storm", "clouds", "space"]
	var falling := zone.get("weather", {}) as Dictionary
	weather.set_weather(
		String(falling.get("kind", "none")),
		float(falling.get("intensity", 0.0))
	)
	sky.queue_redraw()


## How each zone is dressed. `body` is the inside of the mountain, `lift` how
## much paler than the zone's ground colour its skin is, `grows` pictures on
## the flora sheet (make_props.py's FLORA, in order), `sun` how brightly it
## shines: not at all in a storm.
const GROUND_LOOK: Dictionary = {
	"meadow": {"rocky": false, "cover": "grass", "lift": 0.10, "body": "#7a5c3e",
		"grows": [0, 0, 1, 1, 2, 2, 3], "share": 0.62,
		"sun": 1.0, "sun_colour": "#fff1c4"},
	"forest": {"rocky": false, "cover": "grass", "lift": 0.10, "body": "#5a4532",
		"grows": [3, 4, 4, 4, 5, 5, 6], "share": 0.62,
		"sun": 0.35, "sun_colour": "#f1f0d2"},
	"cliffs": {"rocky": true, "cover": "gravel", "lift": 0.16, "body": "#7b6a59",
		"grows": [7, 7, 10], "share": 0.30,
		"sun": 0.9, "sun_colour": "#ffe2ae"},
	"snowline": {"rocky": true, "cover": "snow", "lift": 0.42, "body": "#737880",
		"grows": [8, 8, 8, 7], "share": 0.34,
		"sun": 0.7, "sun_colour": "#fffaf0"},
	"glacier": {"rocky": true, "cover": "snow", "lift": 0.50, "body": "#6fa9c8",
		"grows": [8], "share": 0.36,
		"sun": 0.8, "sun_colour": "#f4fbff"},
	"storm": {"rocky": true, "cover": "ice", "lift": 0.22, "body": "#4c4d57",
		"grows": [8], "share": 0.14,
		"sun": 0.0, "sun_colour": "#ffffff"},
	"clouds": {"rocky": true, "cover": "gravel", "lift": 0.20, "body": "#8c7a68",
		"grows": [10], "share": 0.22,
		"sun": 1.0, "sun_colour": "#ffe3b0"},
	"space": {"rocky": true, "cover": "gravel", "lift": 0.16, "body": "#5c5049",
		"grows": [], "share": 0.0,
		"sun": 1.0, "sun_colour": "#ffffff"},
}


static func _colour(raw: Variant, fallback: Color) -> Color:
	var text := String(raw)
	if text.is_empty() or not Color.html_is_valid(text):
		return fallback
	return Color.html(text)


func _on_run_ended(peak_height: float, grit_earned: float) -> void:
	run_summary.emit(peak_height, grit_earned)
	# NOTE: do not emit grit_awarded here. GameState owns the economy and
	# emits it itself from end_run() with the rock's position; emitting again
	# produced two floaters for the same payout.
	boulder.freeze(true)
	# At the top there is nothing to go again for. The HUD asks what next.
	if GameState.at_summit:
		return
	# Beaten. The boulder goes back down without him, and so the next climb
	# starts at the bottom.
	if use_camps:
		CampManager.back_to_the_bottom()
	_rolling_away = true
	boulder.velocity = minf(boulder.velocity, -0.6)
	if auto_restart and Settings.auto_restart and not _restarting:
		_restarting = true
		_schedule_restart()


func _schedule_restart() -> void:
	var timer := get_tree().create_timer(restart_delay)
	await timer.timeout
	# The player may have hit R in the meantime.
	if _restarting:
		begin_run()
