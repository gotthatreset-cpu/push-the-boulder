class_name Climber
extends Node2D
## The figure pushing the rock, seen from the side.
##
## This replaces the entire first-person rig: the player body, the camera rig,
## the viewmodel arms, the arm rig builder and the arm animation builder -
## roughly 1900 lines, and the source of every visual bug in the 3D build.
## Side-on, the pose is honest: you can see the whole body, so it either looks
## like someone shoving a rock uphill or it does not, and there is no question
## of a limb sweeping through the camera.
##
## He is a STICKMAN: tube limbs, ball joints, a ball head, one colour. The
## shape is deliberate rather than cheap - a side-on figure shoving a rock
## has to read as a pose from across the screen, and a stick figure is the
## most legible pose-reading shape there is.
##
## He is drawn from a Blender sheet of animation cycles
## (tools/blender/make_climber.py), with the hand-drawn version below kept as
## a fallback. The sheet's poses come from the SAME maths as the fallback -
## the script is a port of _draw() - so the two are the same character and
## not two figures that happen to share a name.
##
## Joints are computed with the SAME two-bone IK the 3D arms used, because
## the problem is identical - put a hand on the rock, bend the elbow sensibly
## - and it was already solved.
##
## Everything is in metres and converted at draw time.

## Height from heel to the top of the head, in metres.
@export var body_height: float = 1.78
## The figure's colour, and a darker one for the limbs on the far side.
## A stickman is one colour, apart from any gloves he has bought.
@export var cloth: Color = Color(0.42, 0.38, 0.52)
@export var cloth_dark: Color = Color(0.30, 0.27, 0.38)

## How hard the figure is currently shoving, 0..1. Drives the lean, the stride
## and the strain in the arms.
var effort: float = 0.0
## Metres along the hill.
var distance: float = 0.0
## Where the rock is, in metres-space, and how big it is. The world says
## where the rock is; THIS CLASS decides where to put its hands on it.
##
## It used to be given a finished hand position instead, worked out in
## game_world.gd. That split the decision across two files, and the half
## that lived over there aimed at the point on the rock nearest his FEET -
## which on a boulder 2.7 m across is low on the face and almost beneath
## him. Keeping the whole decision here is also what lets validate test it:
## a check that only exercised the clamp passed happily while the figure was
## visibly shoving with his chest, because the mistake was in the other half.
var rock_centre: Vector2 = Vector2.ZERO
var rock_radius: float = 0.0
## Set while the figure has lost the rock and is standing up.
var slipping: bool = false

var _slope: Slope = null
var _stride: float = 0.0
var _lean: float = 0.0
var _breath: float = 0.0
var _cycle: int = CYCLE_PUSH
var _from_cycle: int = CYCLE_PUSH
var _fade: float = 1.0

## Limb lengths as fractions of body height, from rough human proportion.
const UPPER_ARM := 0.172
const FOREARM := 0.157
const THIGH := 0.245
const SHIN := 0.238

## Which way each joint folds, for a figure facing up-hill (+x), y up.
## Elbows drop below the arm and trail behind a hanging one; knees lead.
## Both signs were the other way round for a long time, giving him elbows
## that folded upward and knees that folded backward like a bird's. validate
## measures the direction, because a wrong sign still solves perfectly.
const ELBOW_BEND := -1.0
const KNEE_BEND := 1.0

# --- the Blender sheet; see tools/blender/make_climber.py and docs/ASSETS.md
const SHEET: Texture2D = preload("res://assets/sprites/climber_cycles.png")
const SHEET_TILE := Vector2(256.0, 256.0)
const SHEET_COLUMNS := 8
const CYCLE_FRAMES := 16
const CYCLE_PUSH := 0
const CYCLE_REST := 1
const CYCLE_STAND := 2
const CYCLE_COUNT := 3
## Metres of world one tile covers, and how far in from its LEFT edge the
## figure's origin - the foot on the ground - sits. He is not centred in his
## tile because he reaches forward, so the engine is told rather than
## assuming the middle.
const SHEET_METRES := Vector2(2.20, 2.20)
const SHEET_ORIGIN_X := 0.80
## Measured by pack_sheet.py. Re-render and these change.
const SHEET_MEAN := 0.695
const SHEET_PEAK := 0.796
## The same frames with everything but the hands cut away, tinted with the
## Gloves cosmetic and laid over the top.
const GLOVE_SHEET: Texture2D = preload("res://assets/sprites/climber_gloves.png")
const GLOVE_MEAN := 0.655
const GLOVE_PEAK := 0.788

## What the sheet's baked hand position was derived from: the starter
## boulder's radius and GameWorld.climber_back_off. The hands are painted
## into the sheet, so if either of these moves the hands stop meeting the
## rock and NOTHING about the sprite would say so. validate checks the pair.
## How far the hands press INTO the rock, measured against its NOMINAL
## radius - the sphere the physics uses.
##
## Larger than it sounds like it should be, for a reason worth writing down.
## The drawn boulder is not that sphere: it is a lumpy Blender render whose
## silhouette dips well inside the nominal radius in places, and rolls, so
## which places changes every frame. A hand placed exactly on the nominal
## sphere was measured 5 px - about 0.11 m - clear of the DRAWN edge.
##
## Going deep is safe here and shallow is not, because the climber is added
## to the scene after the boulder and therefore draws on top of it: a hand
## inside the stone is still visible and simply reads as pressed against it,
## while a hand outside hangs in the sky with nothing under it.
const GRIP_BITE := 0.18

## Heights up the body, as fractions of it, that the two hands aim from.
##
## Two hands on a boulder sit at two different heights, and aiming them from
## the chest and from the waist is what produces that. The far hand used to
## be the near hand plus a flat (-0.09, -0.11) in free space - which, because
## the rock's surface curves away, moved it OFF the stone and left it
## hanging in the gap. Both are projected onto the rock itself now.
const NEAR_AIM := 0.58
const FAR_AIM := 0.46


const SPRITE_ROCK_RADIUS := 1.35
const SPRITE_BACK_OFF := 0.85

## Below this effort he is coasting behind the rock rather than driving it.
const PUSH_EFFORT := 0.35
## Seconds to cross-fade between cycles. The cycles are baked at fixed
## leans, so switching outright snaps the whole body a hand's width in one
## frame; dissolving across two frames of a walk is invisible, and the snap
## is not.
const CYCLE_FADE := 0.18


func setup(slope: Slope) -> void:
	_slope = slope


## Advance the animation. `speed` is the rock's speed in metres/second.
func step(delta: float, speed: float) -> void:
	# The stride clock runs on distance covered, not on time, so the legs
	# never cycle while standing still - the single thing that makes a walk
	# look like a treadmill.
	_stride += speed * delta * 2.4
	_breath += delta * (1.6 + effort * 2.2)
	# Lean into the push, and stand up when the rock is gone.
	var wanted := 0.0 if slipping else effort
	_lean = lerpf(_lean, wanted, 1.0 - exp(-7.0 * delta))

	var now := _wanted_cycle()
	if now != _cycle:
		_from_cycle = _cycle
		_cycle = now
		_fade = 0.0
	_fade = minf(_fade + delta / CYCLE_FADE, 1.0)
	_sync_transform()


func _wanted_cycle() -> int:
	if slipping:
		return CYCLE_STAND
	return CYCLE_PUSH if effort >= PUSH_EFFORT else CYCLE_REST


## Where in its own cycle a given cycle should be.
##
## push and rest run on the STRIDE clock, which advances with distance
## covered, so the legs never walk on the spot. stand runs on the BREATH
## clock, which advances with time - an idle that only animates while you are
## moving is not an idle, and the rock is gone by the time this one plays.
func _cycle_phase(cycle: int) -> float:
	return _breath if cycle == CYCLE_STAND else _stride


func _sync_transform() -> void:
	if _slope == null:
		return
	var foot := _slope.point_at_distance(distance)
	position = Slope.to_pixels(foot)
	# Stand square to the hill rather than to the world, so the figure does
	# not look like it is falling over backwards on a steep pitch.
	rotation = -_slope.incline_at_distance(distance)
	queue_redraw()


## Two-bone IK: given a shoulder and a target, where does the elbow go?
##
## The law of cosines, same as the 3D arms used. `flip` picks which way the
## joint bends - elbows back, knees forward.
static func _solve_joint(
	root: Vector2, target: Vector2, bone_a: float, bone_b: float, flip: float
) -> Vector2:
	var to_target := target - root
	var span := to_target.length()
	# Clamp to what the limb can actually reach, so a target too far away
	# gives a straight limb rather than a NaN.
	span = clampf(span, absf(bone_a - bone_b) + 0.001, bone_a + bone_b - 0.001)
	if span <= 0.0001:
		return root + Vector2(bone_a, 0.0)
	var direction := to_target.normalized()
	# Distance along the root->target line to the joint's projection.
	var along := (span * span + bone_a * bone_a - bone_b * bone_b) / (2.0 * span)
	var across_sq := bone_a * bone_a - along * along
	var across := sqrt(maxf(across_sq, 0.0))
	var side := Vector2(-direction.y, direction.x) * flip
	return root + direction * along + side * across


func _draw() -> void:
	if SHEET != null:
		_draw_sheet()
		return
	_draw_figure()


# ------------------------------------------------------------- the sheet

## The rendered stickman, cross-faded between cycles.
##
## No transform work: this node is already standing at the foot point and
## already rotated square to the hill, so the tile goes straight down in
## local pixels.
func _draw_sheet() -> void:
	if _fade < 1.0:
		_draw_cycle(_from_cycle, 1.0 - _fade)
	_draw_cycle(_cycle, _fade)


func _draw_cycle(cycle: int, alpha: float) -> void:
	if alpha <= 0.0:
		return
	var step := wrapi(
		roundi(_cycle_phase(cycle) / TAU * CYCLE_FRAMES), 0, CYCLE_FRAMES
	)
	var frame := cycle * CYCLE_FRAMES + step
	var source := Rect2(
		float(frame % SHEET_COLUMNS) * SHEET_TILE.x,
		float(frame / SHEET_COLUMNS) * SHEET_TILE.y,
		SHEET_TILE.x, SHEET_TILE.y
	)
	var tint := SpriteTint.for_colour(cloth, SHEET_MEAN, SHEET_PEAK)
	tint.a *= alpha
	var ppm := Slope.PIXELS_PER_METRE
	# The tile's bottom edge is the ground - the Blender camera's frame
	# starts at z = 0 - so this hangs the tile UP from the origin.
	var place := Rect2(
		-SHEET_ORIGIN_X * ppm, -SHEET_METRES.y * ppm,
		SHEET_METRES.x * ppm, SHEET_METRES.y * ppm
	)
	draw_texture_rect_region(SHEET, place, source, tint)

	var worn := Cosmetics.arm_colours()
	if bool(worn["gloved"]):
		var glove := SpriteTint.for_colour(worn["glove"], GLOVE_MEAN, GLOVE_PEAK)
		glove.a *= alpha
		draw_texture_rect_region(GLOVE_SHEET, place, source, glove)


# ---------------------------------------------------------- the fallback

## The drawn stickman, used when the sheet is missing.
##
## Deliberately plainer than the sheet: the same skeleton and the same IK,
## but none of the animation craft the render carries - no surge, no head
## bob, no depth between the near and far limbs, because flat polygons
## cannot sell any of it.
##
## It is a WEAKER safety net than it looks. SHEET is a preload, so deleting
## the PNG from the project is a parse error and this never gets the chance
## to run; what the null check actually covers is a sheet that fails to load
## out of an exported pack. Its real value is as the reference the Blender
## script is ported from - the pose maths lives here, in a form that can be
## read and tested without rendering anything.
func _draw_figure() -> void:
	var h := body_height
	var lean := _lean

	# --- the skeleton, in metres, local to the foot on the ground ---
	# Leaning forward tips the whole torso up-hill and drops the hips.
	var hip := Vector2(0.06 + lean * 0.10, h * 0.50 - lean * 0.045)
	var shoulder_mid := shoulder_at(h, lean)
	var head := head_at(h, lean)

	# Breathing: the chest rises, harder the more effort is going in.
	var breath := sin(_breath) * (0.004 + effort * 0.010)
	shoulder_mid.y += breath
	head.y += breath

	# --- legs: a stride driven by distance ---
	var cycle := _stride
	var front_phase := sin(cycle)
	var back_phase := sin(cycle + PI)
	# Braced wide when shoving hard, closer together when strolling.
	var spread := 0.16 + effort * 0.20
	var lift := 0.0 if slipping else 0.06

	var front_foot := Vector2(spread + front_phase * 0.17, maxf(front_phase, 0.0) * lift)
	var back_foot := Vector2(-spread + back_phase * 0.17, maxf(back_phase, 0.0) * lift)

	var front_knee := _solve_joint(hip, front_foot, h * THIGH, h * SHIN, KNEE_BEND)
	var back_knee := _solve_joint(hip, back_foot, h * THIGH, h * SHIN, KNEE_BEND)

	# Only a figure that is actually driving grips the rock. Resting, he has
	# let go, and reaching for it from a shoulder that can no longer get
	# there just leaves him stiff-armed at thin air.
	var gripping := effort >= PUSH_EFFORT and not slipping
	var local_hands := _local_hand_target(h) if gripping else _idle_hand(h, 0.0)
	var far_hands := hand_on_rock(h, FAR_AIM) if gripping \
		else _idle_hand(h, -0.05)
	var far_shoulder := shoulder_mid + Vector2(0.0, -0.02)
	var far_elbow := _solve_joint(
		far_shoulder, far_hands, h * UPPER_ARM, h * FOREARM, ELBOW_BEND
	)

	# --- far side first, so the near limbs read as nearest ---
	_limb(back_foot, back_knee, hip, cloth_dark)
	_limb(far_shoulder, far_elbow, far_hands, cloth_dark)
	draw_circle(_px(far_hands), HAND * Slope.PIXELS_PER_METRE, cloth_dark)

	# --- spine and head: a stickman has no torso slab ---
	_capsule(hip, shoulder_mid, SPINE, SPINE, cloth)
	_capsule(shoulder_mid, head, BONE, BONE, cloth)
	draw_circle(_px(head), h * 0.072 * Slope.PIXELS_PER_METRE, cloth)

	# --- near leg and near arm ---
	_limb(front_foot, front_knee, hip, cloth)
	var near_elbow := _solve_joint(
		shoulder_mid, local_hands, h * UPPER_ARM, h * FOREARM, ELBOW_BEND
	)
	_limb(shoulder_mid, near_elbow, local_hands, cloth)
	draw_circle(_px(local_hands), HAND * Slope.PIXELS_PER_METRE, cloth)


## Where the hands go, in the figure's own space.
##
## Aimed at the point on the rock nearest his CHEST - not his feet, which is
## low on a boulder this size and pulls the hands down under his own chin -
## sunk GRIP_BITE into the surface so they read as gripping rather than
## hovering, then clamped to what an arm can reach FROM THE SHOULDER THE ARM
## HANGS FROM. That last part was measured from a fixed point near the feet
## for a long time, while the limb was solved from the leaning shoulder half
## a metre further forward, so the clamp pulled the hands roughly that far
## short and they ended up BEHIND the leading shoulder.
func _local_hand_target(h: float) -> Vector2:
	return hand_on_rock(h, NEAR_AIM)


## Hands when he is NOT holding the rock: forward of the hip, swinging with
## the stride. Forward rather than flat against the body, because arms tucked
## into the silhouette read as a figure with no arms at all once he is only a
## hundred pixels tall.
func _idle_hand(h: float, back: float) -> Vector2:
	return Vector2(0.26 + back + sin(_stride) * 0.022, h * 0.42)


## A grip point on the rock, aimed from `aim` of the way up the body.
##
## The aim height is what decides WHERE on the curve the hand lands: aiming
## from the chest finds a point high on the near face, aiming from the hip
## finds one lower down. Running it twice is how both hands end up on the
## stone at sensible, different heights.
func hand_on_rock(h: float, aim: float) -> Vector2:
	var shoulder := shoulder_at(h, _lean)
	var reach := h * (UPPER_ARM + FOREARM)
	# Nothing to push: hands out in front, where they would be on a rock.
	var idle := shoulder + Vector2(reach * 0.88, -reach * 0.30)
	if rock_radius <= 0.0:
		return idle
	var centre := to_local(Slope.to_pixels(rock_centre)) / Slope.PIXELS_PER_METRE
	# to_local gives screen-space (y down); flip back to metres-space.
	centre.y = -centre.y
	var toward := centre - Vector2(0.0, h * aim)
	if toward.length() < 0.001:
		return idle
	var grip := centre - toward.normalized() \
		* maxf(rock_radius - GRIP_BITE, 0.05)
	var from_shoulder := grip - shoulder
	if from_shoulder.length() > reach * 0.98:
		from_shoulder = from_shoulder.normalized() * reach * 0.98
	return shoulder + from_shoulder


## Where the shoulders sit for a given lean, in metres from the foot.
##
## Static and public because three things need to agree about it: the drawn
## figure, the hand-target clamp above, and tools/blender/make_climber.py,
## which ports it. They disagreed before, and that was the whole bug.
static func shoulder_at(h: float, lean: float) -> Vector2:
	var hip := Vector2(0.06 + lean * 0.10, h * 0.50 - lean * 0.045)
	return hip + Vector2(0.10 + lean * 0.26, h * 0.30 - lean * 0.055)


## The head's centre. Shared for the same reason as the shoulders.
##
## The rise was h * 0.105, which put the bottom of the skull 0.06 m above
## the shoulder ball - close enough that the head sat ON the shoulders with
## no neck at all. A stickman needs the gap: the neck is most of what says
## which way the figure is facing.
static func head_at(h: float, lean: float) -> Vector2:
	return shoulder_at(h, lean) + Vector2(0.035 + lean * 0.075, h * 0.140)


## Limb widths in metres, twice the Blender tube radii so the drawn figure
## and the rendered one are the same thickness.
const BONE := 0.068
const SPINE := 0.092
const JOINT := 0.080
const HAND := 0.104

## Draw a two-bone limb as two capsules with a ball joint between them.
## Uniform width, because that is what makes a stick figure a stick figure -
## the tapering version read as a small muscular man rather than as a stick.
func _limb(
	tip: Vector2, joint: Vector2, root: Vector2, colour: Color
) -> void:
	_capsule(root, joint, BONE, BONE, colour)
	_capsule(joint, tip, BONE, BONE, colour)
	draw_circle(_px(joint), JOINT * 0.5 * Slope.PIXELS_PER_METRE, colour)


## A tapering capsule between two points, as a four-point polygon with round
## caps. Flat colour, no outline - the silhouette does the work.
func _capsule(
	a: Vector2, b: Vector2, width_a: float, width_b: float, colour: Color
) -> void:
	var pa := _px(a)
	var pb := _px(b)
	var along := pb - pa
	if along.length_squared() < 0.0001:
		return
	var side := Vector2(-along.y, along.x).normalized()
	var ha := width_a * 0.5 * Slope.PIXELS_PER_METRE
	var hb := width_b * 0.5 * Slope.PIXELS_PER_METRE
	draw_colored_polygon(PackedVector2Array([
		pa + side * ha, pb + side * hb, pb - side * hb, pa - side * ha,
	]), colour)
	draw_circle(pa, ha, colour)
	draw_circle(pb, hb, colour)


## Metres-space (y up) to this node's local pixel-space (y down).
static func _px(metres: Vector2) -> Vector2:
	return Vector2(metres.x, -metres.y) * Slope.PIXELS_PER_METRE
