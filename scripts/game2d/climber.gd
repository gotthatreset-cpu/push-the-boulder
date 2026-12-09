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
## The figure is drawn as a stick-and-capsule skeleton in flat colour. Joints
## are computed with the SAME two-bone IK the 3D arms used, because the
## problem is identical - put a hand on the rock, bend the elbow sensibly -
## and it was already solved.
##
## Everything is in metres and converted at draw time.

## Height from heel to the top of the head, in metres.
@export var body_height: float = 1.78
## Skin and cloth colours. Cosmetics override these.
@export var skin: Color = Color(0.80, 0.62, 0.48)
@export var cloth: Color = Color(0.42, 0.38, 0.52)
@export var cloth_dark: Color = Color(0.30, 0.27, 0.38)
@export var hair: Color = Color(0.22, 0.18, 0.16)

## How hard the figure is currently shoving, 0..1. Drives the lean, the stride
## and the strain in the arms.
var effort: float = 0.0
## Metres along the hill.
var distance: float = 0.0
## Where the hands should land, in metres-space. The world sets this to the
## rock's near face so the hands actually touch it.
var hand_target: Vector2 = Vector2.ZERO
## Set while the figure has lost the rock and is standing up.
var slipping: bool = false

var _slope: Slope = null
var _stride: float = 0.0
var _lean: float = 0.0
var _breath: float = 0.0

## Limb lengths as fractions of body height, from rough human proportion.
const UPPER_ARM := 0.172
const FOREARM := 0.157
const THIGH := 0.245
const SHIN := 0.238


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
	_sync_transform()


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
	var h := body_height
	var lean := _lean

	# --- the skeleton, in metres, local to the foot on the ground ---
	# Leaning forward tips the whole torso up-hill and drops the hips.
	var hip := Vector2(0.06 + lean * 0.10, h * 0.50 - lean * 0.045)
	var shoulder_mid := hip + Vector2(
		0.10 + lean * 0.26, h * 0.30 - lean * 0.055
	)
	var head := shoulder_mid + Vector2(0.035 + lean * 0.075, h * 0.105)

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

	# Knees bend forward (up-hill), so flip is negative on this layout.
	var front_knee := _solve_joint(hip, front_foot, h * THIGH, h * SHIN, -1.0)
	var back_knee := _solve_joint(hip, back_foot, h * THIGH, h * SHIN, -1.0)

	_limb(back_foot, back_knee, hip, 0.055, 0.065, cloth_dark)
	# --- arms: both reach for the rock ---
	var local_hands := _local_hand_target(h)
	var far_shoulder := shoulder_mid + Vector2(0.0, -0.02)
	var far_elbow := _solve_joint(
		far_shoulder, local_hands + Vector2(-0.03, -0.05),
		h * UPPER_ARM, h * FOREARM, 1.0
	)
	_limb(far_shoulder, far_elbow, local_hands + Vector2(-0.03, -0.05),
		0.040, 0.034, skin.darkened(0.22))

	# --- torso ---
	_torso(hip, shoulder_mid)

	# --- head ---
	var head_r := h * 0.072
	draw_circle(_px(head), head_r * Slope.PIXELS_PER_METRE, skin)
	# Hair on the back of the skull, which is what gives the head a facing.
	draw_arc(
		_px(head), head_r * Slope.PIXELS_PER_METRE,
		deg_to_rad(40.0), deg_to_rad(230.0), 16,
		hair, head_r * 0.62 * Slope.PIXELS_PER_METRE
	)

	# --- near leg and near arm, drawn last so they read as nearest ---
	_limb(front_foot, front_knee, hip, 0.058, 0.068, cloth)
	var near_shoulder := shoulder_mid
	var near_elbow := _solve_joint(
		near_shoulder, local_hands, h * UPPER_ARM, h * FOREARM, 1.0
	)
	_limb(near_shoulder, near_elbow, local_hands, 0.044, 0.036, skin)
	# Hands.
	draw_circle(_px(local_hands), 0.055 * Slope.PIXELS_PER_METRE, skin)


## The hand target in the figure's own space, clamped to somewhere an arm can
## actually reach. The world hands us a point on the rock; if the rock is too
## far away the arms straighten out toward it rather than tearing off.
func _local_hand_target(h: float) -> Vector2:
	var reach := h * (UPPER_ARM + FOREARM)
	var shoulder_height := h * 0.80
	if hand_target == Vector2.ZERO:
		return Vector2(0.30 + _lean * 0.12, shoulder_height - 0.05)
	var local := to_local(Slope.to_pixels(hand_target)) / Slope.PIXELS_PER_METRE
	# to_local gives screen-space (y down); flip back to metres-space.
	local.y = -local.y
	var from_shoulder := local - Vector2(0.10, shoulder_height)
	if from_shoulder.length() > reach * 0.98:
		from_shoulder = from_shoulder.normalized() * reach * 0.98
	return Vector2(0.10, shoulder_height) + from_shoulder


## Draw a two-bone limb as two tapering capsules with a joint between them.
func _limb(
	tip: Vector2, joint: Vector2, root: Vector2,
	root_width: float, tip_width: float, colour: Color
) -> void:
	_capsule(root, joint, root_width, (root_width + tip_width) * 0.5, colour)
	_capsule(joint, tip, (root_width + tip_width) * 0.5, tip_width, colour)
	draw_circle(_px(joint), (root_width + tip_width) * 0.5
		* 0.5 * Slope.PIXELS_PER_METRE, colour)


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


## The torso: a tapered slab from hips to shoulders, widest at the chest.
func _torso(hip: Vector2, shoulder: Vector2) -> void:
	var along := shoulder - hip
	if along.length_squared() < 0.0001:
		return
	var side := Vector2(-along.y, along.x).normalized()
	var hip_w := 0.105 * Slope.PIXELS_PER_METRE
	var chest_w := 0.135 * Slope.PIXELS_PER_METRE
	var mid := hip.lerp(shoulder, 0.55)
	draw_colored_polygon(PackedVector2Array([
		_px(hip) + side * hip_w,
		_px(mid) + side * chest_w,
		_px(shoulder) + side * chest_w * 0.86,
		_px(shoulder) - side * chest_w * 0.86,
		_px(mid) - side * chest_w,
		_px(hip) - side * hip_w,
	]), cloth)


## Metres-space (y up) to this node's local pixel-space (y down).
static func _px(metres: Vector2) -> Vector2:
	return Vector2(metres.x, -metres.y) * Slope.PIXELS_PER_METRE
