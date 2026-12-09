extends SceneTree
## Works out the arm pose angles instead of guessing them.
##
## The viewmodel poses were hand-authored Euler angles, and they were wrong:
## shoulder.x = -52 degrees tips the upper arm DOWNWARD, so the arms left the
## bottom of the frame and the player saw two stumps. Tuning numbers you
## cannot see is how that happened twice.
##
## So this solves the geometry instead. Give it where the WRIST should end up,
## in the rig root's space, and it runs two-bone inverse kinematics to produce
## the shoulder and elbow angles that put it there. The numbers it prints get
## pasted into ArmAnimBuilder.POSES, so the runtime stays exactly as it was -
## clips, state machine and all - with correct numbers in it.
##
##   godot --headless --path . --script res://tools/solve_arm_pose.gd

const UPPER := 0.30
const FOREARM := 0.27

## Rig root, relative to the camera. The arms hang from here.
const ROOT := Vector3(0.26, -0.38, 0.14)

## Where the wrist wants to be for each pose, in CAMERA space, for the right
## arm. The left is mirrored at runtime.
##
## The rock surface sits about 0.33 m in front of the camera when you are
## against it, and the hand adds roughly 0.10 m past the wrist - so a wrist at
## z = -0.26 puts the palm on the rock.
## With the shoulder at y = -0.50 the whole upper arm stays below the frame,
## so these only have to put the WRIST somewhere the forearm and hand read
## well: lower third of the screen, angled in from the corners.
##
## At 80 degrees vertical FOV the bottom of the screen at z = -0.30 is about
## y = -0.25, so a wrist at -0.21 is just inside it.
const TARGETS := {
	"rest":           Vector3(0.20, -0.25, -0.26),
	"rest_sway":      Vector3(0.205, -0.235, -0.255),
	"rest_low":       Vector3(0.23, -0.31, -0.21),
	"contact":        Vector3(0.165, -0.20, -0.30),
	"contact_strain": Vector3(0.158, -0.185, -0.325),
	"contact_hard":   Vector3(0.152, -0.175, -0.345),
	"slip_mid":       Vector3(0.24, -0.27, -0.20),
	"wipe_brow":      Vector3(0.09, -0.02, -0.24),
	"pump_up":        Vector3(0.17, -0.02, -0.24),
	"pump_down":      Vector3(0.18, -0.24, -0.24),
}


func _initialize() -> void:
	print("\n# Solved from tools/solve_arm_pose.gd - see that file before editing.")
	print("# root %s, upper %.2f m, forearm %.2f m\n" % [ROOT, UPPER, FOREARM])

	for name: String in TARGETS:
		var target: Vector3 = TARGETS[name]
		var solved := _solve(target - ROOT)
		var reached := _forward(solved.x, solved.y)
		var error := (reached + ROOT).distance_to(target)
		print('\t"%s": {' % name)
		print('\t\t"shoulder": Vector3(%.1f, %.1f, %.1f),'
			% [solved.x, solved.z, 0.0])
		print('\t\t"elbow": Vector3(%.1f, 0.0, 0.0),' % solved.y)
		print('\t\t# wrist lands at %s, %.1f mm from target'
			% [_round(reached + ROOT), error * 1000.0])
		print('\t},')

	quit()


## Two-bone IK in the plane containing the root and the target.
##
## Returns (shoulder pitch, elbow bend, shoulder yaw) in degrees. The limbs
## point along -Z, so "pitch" is a rotation about X that lifts that axis.
func _solve(to_target: Vector3) -> Vector3:
	var distance := clampf(
		to_target.length(), absf(UPPER - FOREARM) + 0.001, UPPER + FOREARM - 0.001
	)

	# How far the elbow must bend: law of cosines on the triangle
	# root -> elbow -> wrist.
	var cos_elbow := (UPPER * UPPER + FOREARM * FOREARM - distance * distance) \
		/ (2.0 * UPPER * FOREARM)
	var elbow_interior := acos(clampf(cos_elbow, -1.0, 1.0))
	# The joint's own angle is the supplement: zero is a straight arm.
	var elbow_bend := PI - elbow_interior

	# And how far off the straight line to the target the upper arm sits.
	var cos_offset := (UPPER * UPPER + distance * distance - FOREARM * FOREARM) \
		/ (2.0 * UPPER * distance)
	var offset := acos(clampf(cos_offset, -1.0, 1.0))

	# Aim at the target, then open the shoulder by that offset. Yaw first so
	# the arm swings inward or outward; pitch lifts it.
	var flat := Vector2(to_target.x, to_target.z).length()
	var yaw := atan2(to_target.x, -to_target.z)
	var pitch := atan2(to_target.y, flat) + offset

	return Vector3(
		rad_to_deg(pitch), rad_to_deg(-elbow_bend), rad_to_deg(yaw)
	)


## Where the wrist actually ends up, so the solution can be checked rather
## than trusted.
func _forward(pitch_deg: float, elbow_deg: float) -> Vector3:
	var shoulder := Basis.from_euler(
		Vector3(deg_to_rad(pitch_deg), 0.0, 0.0)
	)
	var elbow := Basis.from_euler(Vector3(deg_to_rad(elbow_deg), 0.0, 0.0))
	var upper_end := shoulder * Vector3(0.0, 0.0, -UPPER)
	var forearm_dir := (shoulder * elbow) * Vector3(0.0, 0.0, -FOREARM)
	return upper_end + forearm_dir


static func _round(v: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [v.x, v.y, v.z]
