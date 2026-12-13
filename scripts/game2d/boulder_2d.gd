class_name Boulder2D
extends Node2D
## The rock.
##
## WHY THIS IS NOT A RigidBody2D.
##
## The 3D version used a RigidBody3D and let the physics engine work out where
## the rock went. In two dimensions the whole game happens along one line - the
## hill - so the rock has exactly one degree of freedom: how far up it is. A
## hand-solved 1D simulation along that line is:
##
##   - deterministic, so a playtest run gives the same answer every time and
##     pacing can be asserted rather than hoped for;
##   - immune to the tunnelling and jitter a fast circle on a polyline gets;
##   - exactly the force balance the 3D game had, so the climb rate carries
##     over instead of having to be re-tuned by feel.
##
## The force balance, unchanged from the 3D game:
##
##     F = F_push - m*g*sin(incline) - damping*v
##     a = F / m
##
## The rock still SPINS and still sits on the surface - that is drawing, and
## drawing follows the simulation rather than driving it.

signal slipped(severity: float)
signal rolled_back

## The rolling boulder, modelled and rendered in Blender.
##
## THESE FOUR MUST MATCH tools/blender/make_boulder.py. The script prints
## them at the end of a render for exactly that reason. SPRITE_SPAN is its
## camera's ortho_scale: the width of world, in rock radii, that each tile
## covers, and getting it wrong silently scales the rock away from its own
## physics radius.
const ROLL_SHEET: Texture2D = preload("res://assets/sprites/boulder_roll.png")
## The ones that are more than a colour, from make_special_boulders.py. Frame
## for frame the same roll. Loaded when first pushed: each is 8 MB of picture,
## and he only has one of them in his hands.
const OWN_SHEETS := {
	"marble": "res://assets/sprites/boulder_marble.png",
	"gold": "res://assets/sprites/boulder_gold.png",
	"crystal": "res://assets/sprites/boulder_crystal.png",
	"meteorite": "res://assets/sprites/boulder_meteorite.png",
}
const SHEET_FRAMES := 32
const SHEET_COLUMNS := 8
const SHEET_TILE := 256.0
const SPRITE_SPAN := 2.32 / 2.0
## Measured from the sheet, not guessed: the mean and peak brightness of its
## opaque pixels. pack_sheet.py prints both after every render.
##
## Modulating a grey render by a body colour MULTIPLIES them, so granite at
## 0.46 over a 0.556 render came out at 0.26 and the rock read as a black
## hole. Dividing the colour back out puts the mid-tone where the flat
## drawing used to be, and the peak is used to stop a pale boulder clipping
## to white.
const SHEET_MEAN := 0.532
const SHEET_PEAK := 0.773

## Radius in metres. Drives the drawn size and the mass together, so changing
## boulder type stays one number.
@export var radius: float = 1.35: set = _set_radius
## Mass in kilograms at radius 1.35, scaled by volume if the radius changes.
@export var base_mass: float = 900.0
## Rolling resistance. Velocity-proportional, in newtons per metre/second.
@export var roll_damp: float = 0.25
## How well this kind of rock holds the slope while it is only being braced,
## relative to Granite. The catalogue's `friction`.
##
## It used to reach the rock only through roll_damp, where a third more or less
## is worth about ten newtons out of two and a half thousand. Marble, "polished
## so smooth that it gives up ground the moment you stop", gave up exactly as
## much as Granite, and so was lighter, better paid and free.
@export var slope_grip: float = 1.0

## How much of gravity the climber holds off while their hands are on the
## rock but they are not actively pushing.
##
## WITHOUT THIS THE GAME HAS NO DRAMA. Gravity pulls 2612 N on the starting
## rock and a fresh climber pushes 3600 N, so the margin is thin by design -
## it is a grind. But with nothing bracing it, letting go of the button for a
## third of a second cost more ground than two seconds of pushing could win
## back, and "the boulder got away" stopped being an event: it was just what
## happened constantly.
##
## Braced, the rock creeps back while you catch your breath and only truly
## runs away when you slip or your stamina goes - which is the moment the
## whole game is about.
##
## The starting value; Topspin raises GameState.brace_fraction from it.
const BRACE_FRACTION := 0.75

## Hands on the rock also slow it, per second, so it settles at a creep.
##
## Without this it picked up speed for as long as he rested. A rest lasts until
## the stamina bar is nearly full, so every Deep Lungs made the bar bigger, the
## rest longer and the rock faster: buying stamina is what lost you the boulder,
## and for the first ten minutes nothing got past about fifteen metres.
const BRACE_DRAG := 1.5

## Metres per second squared, DELIBERATELY NOT the project's 2D gravity
## setting.
##
## That setting is in PIXELS per second squared and defaults to 980; dividing
## it by the 48 px/m draw scale gives 20.4 m/s², more than twice Earth. The
## first smoke test of the 2D game had the rock rolling four metres backwards
## with the push held down, because 900 kg at 20.4 m/s² on a 14° slope needs
## 4443 N to hold and the player can produce 3600 N.
##
## 12.0 is the value the 3D build used (physics/3d/default_gravity), and the
## whole upgrade economy was balanced against it.
const GRAVITY := 12.0

## Reaching the foot of the hill faster than this, in m/s, is heard.
const HARD_LANDING := 2.0

## Surfaces the rock can be on, matching the 3D version exactly.
##   friction  scales rolling resistance
##   damp      extra resistance (mud is sticky, ice is not)
##   push      how much of your push survives the surface
const SURFACES := {
	"rock": { "friction": 1.0, "damp": 0.0, "push": 1.0, "priority": 0 },
	"mud": { "friction": 1.0, "damp": 1.4, "push": 0.70, "priority": 1 },
	"ice": { "friction": 0.08, "damp": 0.0, "push": 1.0, "priority": 2 },
}

## Distance along the hill, in metres. The single state variable.
var distance: float = 0.0
## Velocity along the hill, metres per second. Positive is up-hill.
var velocity: float = 0.0
## Spin, radians. Cosmetic, derived from distance travelled.
var spin: float = 0.0

var mass: float = 900.0
## The zone's gravity multiplier, as last applied. Space makes the rock
## light; the test reads this rather than inferring it from motion.
var gravity_scale: float = 1.0
## Rolling resistance as last applied, including whatever the surface added.
var effective_damp: float = 0.0
var _slope: Slope = null
var _surface_counts: Dictionary = {}
var _frozen: bool = false
## Newtons applied by something other than the player this frame - wind
## gusts, mostly. Cleared every step, so a caller must keep applying it.
var external_force: float = 0.0
## True while the climber has hands on the rock. Set by whoever is pushing.
var braced: bool = false
## Highest distance reached this run, for roll-back detection.
var _high_water: float = 0.0
var _rolled_back_fired: bool = false

## Light the rock gives off, with the strength in alpha. Clear for plain stone.
var glow := Color(0.0, 0.0, 0.0, 0.0): set = _set_glow

## Which boulder it is, by its id in boulders.json.
var kind: String = "granite": set = _set_kind
var _own_sheet: Texture2D = null

var _body_colour := Color(0.47, 0.45, 0.43)
var _shade_colour := Color(0.33, 0.31, 0.30)
var _speck_colour := Color(0.58, 0.56, 0.53)
var _specks: Array[Vector3] = []

## How far the glow reaches, in rock radii.
const GLOW_REACH := 1.75
static var _glow_image: GradientTexture2D = null


func _ready() -> void:
	# AudioManager finds the rock by group, for the rumble and footsteps.
	add_to_group("boulder")
	_set_radius(radius)
	_build_specks()


func setup(slope: Slope) -> void:
	_slope = slope


func _set_radius(value: float) -> void:
	radius = maxf(value, 0.1)
	# Mass scales with volume, so a rock twice as wide is eight times the
	# work - which is what makes the bigger boulders in the catalogue a real
	# trade rather than a skin.
	var ratio := radius / 1.35
	mass = base_mass * ratio * ratio * ratio
	queue_redraw()


## Scatter a few darker specks so the rock reads as rough rather than as a
## flat disc. Stored as (angle, radius_fraction, size) and rotated with the
## spin, which is what sells the rolling.
func _build_specks() -> void:
	var rng := RandomNumberGenerator.new()
	# A fixed seed: every rock looks the same every run, which matters
	# because the specks are how you read the spin.
	rng.seed = 12345
	_specks.clear()
	for i in 14:
		_specks.append(Vector3(
			rng.randf() * TAU,
			rng.randf_range(0.18, 0.82),
			rng.randf_range(0.06, 0.17)
		))


func set_colours(body: Color, shade: Color, speck: Color) -> void:
	_body_colour = body
	_shade_colour = shade
	_speck_colour = speck
	queue_redraw()


func _set_kind(value: String) -> void:
	if value == kind:
		return
	kind = value
	_own_sheet = load(OWN_SHEETS[kind]) as Texture2D if OWN_SHEETS.has(kind) else null
	queue_redraw()


## The rolling pictures of whichever boulder this is.
func sheet() -> Texture2D:
	return _own_sheet if _own_sheet != null else ROLL_SHEET


func _set_glow(value: Color) -> void:
	glow = value
	queue_redraw()


## Set while a hero power has the rock: nothing on the hill slows it.
var unstoppable: bool = false:
	set(value):
		unstoppable = value
		if not value:
			loft = 0.0
## How far off the ground it is, in metres.
var loft: float = 0.0


func freeze(value: bool) -> void:
	_frozen = value
	if value:
		velocity = 0.0


## Place the rock at a distance along the hill with no motion.
func place_at(new_distance: float) -> void:
	distance = maxf(new_distance, 0.0)
	velocity = 0.0
	spin = 0.0
	# A new run never starts in invisible mud: the surface counts are part of
	# the rock's state and have to be cleared with the rest of it.
	_surface_counts.clear()
	external_force = 0.0
	_high_water = distance
	_rolled_back_fired = false
	_sync_transform()


## Which surface the rock is on, from whatever hazard patches claim it.
func surface() -> String:
	var best := "rock"
	var best_priority := -1
	for name: String in _surface_counts:
		if int(_surface_counts[name]) <= 0:
			continue
		var priority := int(SURFACES.get(name, {}).get("priority", 0))
		if priority > best_priority:
			best_priority = priority
			best = name
	return best


func enter_surface(name: String) -> void:
	if not SURFACES.has(name):
		return
	_surface_counts[name] = int(_surface_counts.get(name, 0)) + 1


func exit_surface(name: String) -> void:
	if not _surface_counts.has(name):
		return
	_surface_counts[name] = maxi(int(_surface_counts[name]) - 1, 0)


## The zone's gravity multiplier at the current run's altitude. Readable at
## any time, not merely after a physics step - a test that asks "is the rock
## light in space?" should not have to run the simulation first.
func gravity_at_altitude() -> float:
	# altitude(), not run_start_altitude: that is where the run BEGAN, so a
	# rock pushed up out of the weather into space stayed at full weight until
	# the next run.
	gravity_scale = ZoneManager.gravity_scale_at_height(GameState.altitude())
	return gravity_scale


## Rolling resistance as it stands right now, including the surface.
func current_damp() -> float:
	var data: Dictionary = SURFACES.get(surface(), SURFACES["rock"])
	effective_damp = roll_damp * float(data.get("friction", 1.0)) 		+ float(data.get("damp", 0.0))
	return effective_damp


## The surface's friction multiplier, which mud leaves alone and ice gives
## away. Named for what the tests ask about.
func surface_friction() -> float:
	return float(SURFACES.get(surface(), {}).get("friction", 1.0))


## How much of a push survives the surface underfoot.
func surface_push_mult() -> float:
	return float(SURFACES.get(surface(), {}).get("push", 1.0))


func height() -> float:
	if _slope == null:
		return 0.0
	return _slope.height_at_distance(distance)


## Put the rock somewhere, rolling, with `off_ground` metres of air under it. A
## hero power does this instead of pushing.
func carry_to(where: float, delta: float, off_ground: float) -> void:
	var moved := where - distance
	distance = where
	velocity = moved / maxf(delta, 0.0001)
	loft = off_ground
	spin += moved / maxf(radius, 0.01)
	_track_rollback()
	_sync_transform()


## Advance the simulation. `push_force` is newtons along the hill, already
## scaled by stats, stamina and surface by whoever is pushing.
func step(delta: float, push_force: float) -> void:
	if _frozen or _slope == null or delta <= 0.0:
		return

	var incline := _slope.incline_at_distance(distance)
	var surface_data: Dictionary = SURFACES.get(surface(), SURFACES["rock"])

	# Gravity along the hill, which is what you are actually fighting.
	var g := GRAVITY * gravity_at_altitude()
	var gravity_force := -mass * g * sin(incline)

	# Rolling resistance, always opposing motion.
	var damp := roll_damp * float(surface_data.get("friction", 1.0)) \
		+ float(surface_data.get("damp", 0.0))
	var damp_force := -damp * velocity * mass * 0.1

	# The brace only ever resists SLIDING BACK: it cannot help you climb.
	var brace_force := 0.0
	if braced and velocity <= 0.0:
		brace_force = -gravity_force * brace_share() \
			- velocity * BRACE_DRAG * mass

	# Thin air: the higher he is, the less a push is worth. It is the push that
	# weakens and not the rock that gets heavier, so letting go up here costs
	# the same ground as letting go at the bottom.
	var pushed := push_force / ZoneManager.effort_at_height(GameState.altitude())

	var acceleration := (
		pushed + gravity_force + damp_force + brace_force + external_force
	) / mass
	external_force = 0.0
	velocity += acceleration * delta
	distance += velocity * delta

	if distance < 0.0:
		distance = 0.0
		if velocity < -HARD_LANDING:
			EventBus.boulder_impact.emit(-velocity, position)
		velocity = maxf(velocity, 0.0)

	# Spin follows the distance rolled, so the rock never looks like it is
	# sliding - the one thing that would give away that this is not physics.
	spin += (velocity * delta) / maxf(radius, 0.01)

	_track_rollback()
	_sync_transform()


## Share of gravity the climber's brace holds off with THIS rock: what gets
## past it is divided by the rock's grip. Scaling the part that is lost, not
## the part that is held, keeps it meaningful at every Topspin level and can
## never hold a rock still for free.
func brace_share() -> float:
	return 1.0 - (1.0 - GameState.brace_fraction) / maxf(slope_grip, 0.1)


## Something loose has hit the rock. Momentum is shared out, so the same stone
## that checks Crystal hardly troubles the Meteorite.
func struck_by(other_mass: float, other_velocity: float) -> void:
	if unstoppable:
		# A loose stone does not slow a boulder a superhero has just hit.
		EventBus.boulder_impact.emit(6.0, position)
		return
	var closing := velocity - other_velocity
	if closing <= 0.0:
		return
	velocity -= closing * other_mass / (mass + other_mass)
	EventBus.boulder_impact.emit(closing, position)


## Fire `rolled_back` once per run when the rock loses more ground than the
## player's Grip stat allows.
func _track_rollback() -> void:
	if distance > _high_water:
		_high_water = distance
		_rolled_back_fired = false
		return
	var lost := _high_water - distance
	if lost >= GameState.rollback_limit and not _rolled_back_fired:
		_rolled_back_fired = true
		rolled_back.emit()


## Apply a force this frame from something other than the player.
func apply_force(newtons: float) -> void:
	external_force += newtons


## A slip: the rock gets away from you by `severity` metres of momentum.
func slip(severity: float) -> void:
	if unstoppable:
		return
	velocity -= absf(severity)
	slipped.emit(severity)


func _sync_transform() -> void:
	if _slope == null:
		return
	# Sit the rock's centre one radius off the surface, along the normal.
	var surface_point := _slope.point_at_distance(distance)
	var centre := surface_point + _slope.normal_at(distance) * (radius + loft)
	position = Slope.to_pixels(centre)
	queue_redraw()


func _draw() -> void:
	var r := radius * Slope.PIXELS_PER_METRE
	if glow.a > 0.0:
		var reach := r * GLOW_REACH
		draw_texture_rect(
			_glow_texture(), Rect2(-reach, -reach, reach * 2.0, reach * 2.0),
			false, glow
		)
	if ROLL_SHEET != null:
		_draw_rendered_rock(r)
		return

	# Fallback: the flat drawing this started as. Kept because the sprite
	# sheet is a build artefact and a missing import should cost the look of
	# the rock, not the game.
	draw_circle(Vector2.ZERO, r, _body_colour)
	# A crescent of shade on the down-hill side, so the rock has a lit side.
	draw_circle(Vector2(r * 0.22, r * 0.20), r * 0.86, _shade_colour)
	draw_circle(Vector2(-r * 0.10, -r * 0.12), r * 0.80, _body_colour)
	# Specks, rotated by the spin. This is what makes it read as ROLLING
	# rather than sliding, and it is the whole reason the spin is tracked.
	for speck: Vector3 in _specks:
		var angle := speck.x + spin
		var at := Vector2(cos(angle), sin(angle)) * (r * speck.y)
		draw_circle(at, r * speck.z, _speck_colour)
	# A rim, which keeps the rock readable against dark ground.
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, _shade_colour.darkened(0.25), r * 0.05)


## A soft round falloff, made once and shared. Drawn behind the stone, so only
## the halo past its edge is seen.
static func _glow_texture() -> Texture2D:
	if _glow_image == null:
		_glow_image = GradientTexture2D.new()
		_glow_image.width = 128
		_glow_image.height = 128
		_glow_image.fill = GradientTexture2D.FILL_RADIAL
		_glow_image.fill_from = Vector2(0.5, 0.5)
		_glow_image.fill_to = Vector2(1.0, 0.5)
		_glow_image.gradient = Gradient.new()
		_glow_image.gradient.set_color(0, Color.WHITE)
		_glow_image.gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	return _glow_image


## The Blender-rendered rock, picking the frame that matches the spin.
##
## The frames are a real rotation with the light held still, so the lit side
## stays up the way it should. Rotating a single sprite in 2D would turn the
## highlight with the rock and read as a spinning picture.
func _draw_rendered_rock(r: float) -> void:
	# spin is radians rolled. Frame 0 is zero rotation and the frames advance
	# clockwise, which is the direction the rock turns going up-hill, so the
	# index simply follows spin.
	var frame := wrapi(roundi(spin / TAU * SHEET_FRAMES), 0, SHEET_FRAMES)
	var source := Rect2(
		float(frame % SHEET_COLUMNS) * SHEET_TILE,
		float(frame / SHEET_COLUMNS) * SHEET_TILE,
		SHEET_TILE, SHEET_TILE
	)
	# The render frames a SPRITE_SPAN-wide slice of world for a rock of
	# radius 1, so the tile has to be drawn that much bigger than the rock
	# or the stone comes out undersized against its own collision radius.
	var half := r * SPRITE_SPAN
	draw_texture_rect_region(
		sheet(), Rect2(-half, -half, half * 2.0, half * 2.0), source,
		sheet_tint()
	)


## The body colour, divided back out of the render's own grey so the rock
## lands at the brightness it is meant to be. SpriteTint explains why; the
## hillside scatter sheets need exactly the same correction, so the sum lives
## in one place rather than in each thing that draws a grey render.
##
## Only Granite's is grey. The others are already the colour they should be.
func sheet_tint() -> Color:
	if _own_sheet != null:
		return Color.WHITE
	return SpriteTint.for_colour(_body_colour, SHEET_MEAN, SHEET_PEAK)
