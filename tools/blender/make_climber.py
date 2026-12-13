"""Model the climber in Blender as a stickman and render his animation cycles.

Run it as:

    blender --background --python tools/blender/make_climber.py -- <outdir> [frames] [gloves] [cycle]

`gloves` renders the same 48 frames with everything but the hands cut out,
which gives the engine a layer it can tint for the Gloves cosmetics. Naming a
cycle renders only that one, numbered as it is in the whole set.

THE POSE MATHS IS THE GAME'S OWN, PORTED
`climber.gd` already poses the figure: a lean that grows with effort, a stride
clock, breathing, and a two-bone IK solve for every elbow and knee. Inventing
a second animation here would have given a figure that moved differently from
the one the game falls back on, and two sets of proportions to keep in step.
So `pose()` below is a port of `Climber._draw()`, constant for constant, and
`solve_joint()` is a port of `Climber._solve_joint()` - the same law of
cosines. If the game's proportions change, this must be re-ported and the
sheet re-rendered; `validate` checks the parts of that agreement it can see.

WHAT THE SHEET ADDS OVER THE DRAWN FIGURE
Shape and weight. The drawn figure is flat colour with no modelling at all,
because a canvas polygon has none to give. Here each bone is a real tube lit
from the same upper left as the boulder and the hillside, the near limbs are
pulled toward the camera and the far ones pushed away so the body reads as
having depth, and the animation carries three touches that flat shapes could
not sell: a shoulder SURGE on the power stroke, a head bob at twice stride
frequency, and hands that stay planted on the rock while the body drives
through them - which is what shoving something actually looks like.

FOUR CYCLES, NOT ONE
push  - shoving, full effort, hands on the rock
rest  - still walking behind the rock but not driving, more upright
stand - the rock is gone; upright, arms down, a slow idle sway
cheer - the top: jumping on the spot, twice a cycle, with both arms up

The first two are keyed to the stride clock, which runs on DISTANCE, so the
legs never cycle while standing still. The third is keyed to time, because an
idle that only animates when you move is not an idle.

Cycles on the CPU, not EEVEE: this runs headless on machines with no GPU
context, and EEVEE needs one.
"""

import math
import os
import sys

import bpy  # type: ignore  # provided by Blender, not pip
from mathutils import Vector  # type: ignore

# --- proportions, from climber.gd. Change there, re-port here. -------------
BODY_HEIGHT = 1.78
UPPER_ARM = 0.172
FOREARM = 0.157
THIGH = 0.245
SHIN = 0.238
## Climber.ELBOW_BEND / KNEE_BEND: elbows drop, knees lead.
ELBOW_BEND = -1.0
KNEE_BEND = 1.0

## The two numbers the baked hand position is derived from.
##
## granite is the starter boulder (data/boulders.json) and 0.52 is
## GameWorld.climber_back_off. Both are carried on `Climber` as
## SPRITE_ROCK_RADIUS and SPRITE_BACK_OFF, and `validate` checks them against
## the live values - if either drifts, the baked hands stop meeting the rock
## and nothing about a sprite would otherwise say so.
ROCK_RADIUS = 1.35
BACK_OFF = 0.85
## Climber.GRIP_BITE: how far the hands press into the stone.
GRIP_BITE = 0.18
## Climber.NEAR_AIM / FAR_AIM: the body heights the two hands aim from.
NEAR_AIM = 0.58
FAR_AIM = 0.46


def shoulder_at(lean: float):
    """Port of Climber.shoulder_at(). Where the shoulders sit for a lean."""
    hip = (0.06 + lean * 0.10, BODY_HEIGHT * 0.50 - lean * 0.045)
    return (
        hip[0] + 0.10 + lean * 0.26,
        hip[1] + BODY_HEIGHT * 0.30 - lean * 0.055,
    )


def hand_target(lean: float, aim: float = NEAR_AIM):
    """Where the game's IK puts the hands, derived the same way it is.

    This went wrong twice and both mistakes are worth keeping written down,
    because the pose that came out of them looked plausible enough to ship.

    FIRST: the hands were simply baked BACK_OFF metres ahead at shoulder
    height. That is not where the game puts them, and the arms came out
    folded backwards over the head.

    SECOND: the real derivation was ported faithfully - and faithfully
    reproduced a bug in it. `game_world.gd` aimed at the point on the rock
    nearest the climber's FEET, which on a boulder 2.7 m across is low on
    the face and nearly underneath him; then the clamp measured reach from a
    fixed anchor 0.10 m ahead of the feet while the arm was actually solved
    from the shoulder, which leaning carries out to about 0.52 m. The two
    errors compounded: the hands landed BEHIND the leading shoulder, and the
    figure met the rock with his upper body while his hands hung under his
    chest. He was pushing the boulder with his back.

    Both are fixed in the game now, and this is the corrected derivation:
    aim at the point on the rock nearest the CHEST, and clamp from the
    shoulder the arm really hangs from.
    """
    centre = (ROCK_RADIUS + BACK_OFF, ROCK_RADIUS)
    chest = (0.0, BODY_HEIGHT * aim)
    toward = (centre[0] - chest[0], centre[1] - chest[1])
    span = math.hypot(*toward)
    bite = ROCK_RADIUS - GRIP_BITE
    surface = (
        centre[0] - toward[0] / span * bite,
        centre[1] - toward[1] / span * bite,
    )
    shoulder = shoulder_at(lean)
    dx, dy = surface[0] - shoulder[0], surface[1] - shoulder[1]
    distance = math.hypot(dx, dy)
    reach = BODY_HEIGHT * (UPPER_ARM + FOREARM) * 0.98
    if distance > reach:
        dx, dy = dx / distance * reach, dy / distance * reach
    return (shoulder[0] + dx, shoulder[1] + dy)


# --- the sheet ------------------------------------------------------------
TILE = (256, 256)
COLUMNS = 8
FRAMES_PER_CYCLE = 16
## Metres of world the tile covers.
##
## Square, and 2.20 m when the figure is 1.78 m, because once his arms reach
## properly forward he is nearly as wide as he is tall: back heel at -0.58,
## fingertips at +1.06. The first tile was 1.65 m wide and cut his hands off
## at the wrist - which, on a figure meant to be pushing with his hands, is
## the one thing that must not be cropped.
TILE_METRES = (2.20, 2.20)
## Metres from the tile's LEFT edge to the figure's origin, which is the foot
## on the ground. The figure is not centred in his tile - he reaches forward -
## so the engine cannot assume the middle and is told this instead.
ORIGIN_X = 0.80

CYCLES = ("push", "rest", "stand", "cheer")
SAMPLES = 48
## Tube radii, in metres. A stickman, so these are thin and nearly uniform;
## the spine is the only part given any bulk.
BONE_R = 0.034
SPINE_R = 0.046
JOINT_R = 0.040
HAND_R = 0.052
FOOT_R = 0.048
HEAD_R = BODY_HEIGHT * 0.072
## How far limbs are pushed from the body plane so near and far read apart.
DEPTH = 0.13


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


# --------------------------------------------------------------------------
# the pose - a port of Climber._draw()
# --------------------------------------------------------------------------

def solve_joint(root, target, bone_a, bone_b, flip):
    """Two-bone IK by the law of cosines. Port of Climber._solve_joint()."""
    to_target = (target[0] - root[0], target[1] - root[1])
    span = math.hypot(*to_target)
    # Clamp to what the limb can actually reach, so a target too far away
    # gives a straight limb rather than a NaN.
    span = min(max(span, abs(bone_a - bone_b) + 0.001), bone_a + bone_b - 0.001)
    if span <= 0.0001:
        return (root[0] + bone_a, root[1])
    length = math.hypot(*to_target) or 1.0
    direction = (to_target[0] / length, to_target[1] / length)
    along = (span * span + bone_a * bone_a - bone_b * bone_b) / (2.0 * span)
    across = math.sqrt(max(bone_a * bone_a - along * along, 0.0))
    side = (-direction[1] * flip, direction[0] * flip)
    return (
        root[0] + direction[0] * along + side[0] * across,
        root[1] + direction[1] * along + side[1] * across,
    )


def cheer(t: float) -> dict:
    """Up with a straight body, down into the knees, arms waving above him.
    Outfit.neck_at() and head_at() in the game do the same sums."""
    h = BODY_HEIGHT
    beat = math.sin(t * math.tau * 2.0)
    up, squat = max(beat, 0.0) * 0.15, max(-beat, 0.0) * 0.09
    wave = math.sin(t * math.tau) * 0.06
    rest = shoulder_at(0.0)
    hip = (0.06, h * 0.50 + up - squat)
    shoulder = (rest[0], rest[1] + up - squat)
    head = (shoulder[0] + 0.035, shoulder[1] + h * 0.140)
    feet = ((0.20, up), (-0.14, up))
    near_hand = (shoulder[0] + 0.22 + wave, shoulder[1] + 0.44)
    far_hand = (shoulder[0] - 0.20 + wave, shoulder[1] + 0.46)
    far_shoulder = (shoulder[0], shoulder[1] - 0.02)
    return {
        "hip": hip, "shoulder": shoulder, "head": head,
        "front_foot": feet[0], "back_foot": feet[1],
        "front_knee": solve_joint(hip, feet[0], h * THIGH, h * SHIN, KNEE_BEND),
        "back_knee": solve_joint(hip, feet[1], h * THIGH, h * SHIN, KNEE_BEND),
        "near_hand": near_hand, "far_hand": far_hand,
        "near_elbow": solve_joint(
            shoulder, near_hand, h * UPPER_ARM, h * FOREARM, ELBOW_BEND),
        "far_elbow": solve_joint(
            far_shoulder, far_hand, h * UPPER_ARM, h * FOREARM, -ELBOW_BEND),
    }


def pose(cycle: str, t: float) -> dict:
    """Joint positions in metres, y up, origin at the foot on the ground.

    `t` is the phase through the cycle, 0..1.
    """
    h = BODY_HEIGHT
    if cycle == "cheer":
        return cheer(t)
    standing = cycle == "stand"
    effort = {"push": 1.0, "rest": 0.14, "stand": 0.0, "cheer": 0.0}[cycle]
    lean = effort

    stride = t * math.tau
    front_phase = math.sin(stride)
    back_phase = math.sin(stride + math.pi)

    # Breathing: the chest rises, harder the more effort is going in. Tied to
    # the stride rather than to its own clock so the sheet loops seamlessly -
    # a breath at a free-running rate would jump at the wrap.
    breath = math.sin(stride) * (0.004 + effort * 0.010)

    hip = [0.06 + lean * 0.10, h * 0.50 - lean * 0.045]
    shoulder = list(shoulder_at(lean))
    shoulder[1] += breath

    # SURGE: on the power stroke the whole upper body drives forward into the
    # rock and recovers. Only while actually pushing - a resting figure that
    # lunges looks like he is still working.
    surge = max(front_phase, 0.0) * 0.035 * effort
    shoulder[0] += surge
    hip[0] += surge * 0.45

    head = [
        shoulder[0] + 0.035 + lean * 0.075,
        shoulder[1] + h * 0.140,
    ]
    # Head bob at twice stride frequency: the head dips once per FOOTFALL,
    # and there are two of those per stride.
    head[1] += math.sin(stride * 2.0) * 0.012 - surge * 0.15

    spread = 0.16 + effort * 0.20
    lift = 0.0 if standing else 0.06
    swing = 0.06 if standing else 0.17
    front_foot = (spread + front_phase * swing, max(front_phase, 0.0) * lift)
    back_foot = (-spread + back_phase * swing, max(back_phase, 0.0) * lift)
    front_knee = solve_joint(hip, front_foot, h * THIGH, h * SHIN, KNEE_BEND)
    back_knee = solve_joint(hip, back_foot, h * THIGH, h * SHIN, KNEE_BEND)

    if cycle != "push":
        # Only the push cycle grips the rock.
        #
        # rest used to reach for it too, and could not get there: with the
        # lean mostly gone the shoulder sits back far enough that the arms
        # clamp a quarter of a metre SHORT, so he stood stiff-armed at thin
        # air. He is resting - he has let go - so the arms come down.
        # Forward of the hip, not flat against it: arms tucked into the
        # silhouette read as a figure with no arms at all once he is a
        # hundred pixels tall.
        sway = math.sin(stride) * 0.022
        near_hand = (0.26 + sway, h * 0.42)
        far_hand = (0.21 + sway * 0.7, h * 0.45)
    else:
        # Hands stay PLANTED on the rock while the body drives through them.
        # Moving them with the surge would slide the grip along the stone and
        # undo the whole point of the push. The far hand's small offset is
        # the one climber.gd uses, so the two arms do not overlap exactly.
        # Both projected ONTO the rock, from two body heights. Offsetting
        # the far hand from the near one in free space - which is what this
        # did - slid it off the curve and left it hanging in the gap.
        near_hand = hand_target(lean, NEAR_AIM)
        far_hand = hand_target(lean, FAR_AIM)

    far_shoulder = (shoulder[0], shoulder[1] - 0.02)
    far_elbow = solve_joint(far_shoulder, far_hand, h * UPPER_ARM, h * FOREARM, ELBOW_BEND)
    near_elbow = solve_joint(shoulder, near_hand, h * UPPER_ARM, h * FOREARM, ELBOW_BEND)

    return {
        "hip": tuple(hip), "shoulder": tuple(shoulder), "head": tuple(head),
        "front_foot": front_foot, "back_foot": back_foot,
        "front_knee": front_knee, "back_knee": back_knee,
        "near_hand": near_hand, "far_hand": far_hand,
        "near_elbow": near_elbow, "far_elbow": far_elbow,
    }


# --------------------------------------------------------------------------
# building the figure
# --------------------------------------------------------------------------

def _material(grey: float) -> "bpy.types.Material":
    material = bpy.data.materials.new("stick")
    material.use_nodes = True
    principled = material.node_tree.nodes["Principled BSDF"]
    principled.inputs["Base Color"].default_value = (grey, grey, grey, 1.0)
    principled.inputs["Roughness"].default_value = 0.72
    if "Specular IOR Level" in principled.inputs:
        principled.inputs["Specular IOR Level"].default_value = 0.25
    return material


def _flat(obj) -> None:
    for polygon in obj.data.polygons:
        polygon.use_smooth = False


def _bone(a, b, radius: float, depth: float, material, parts: list) -> None:
    """One limb segment, as a capped tube from a to b.

    `depth` is the metres toward (negative) or away from (positive) the
    camera. Pushing the far arm and leg back and pulling the near ones
    forward is the whole of the depth cue: a stickman drawn in one plane has
    no way to say which leg is which, and the two cross constantly.
    """
    start = Vector((a[0], depth, a[1]))
    end = Vector((b[0], depth, b[1]))
    along = end - start
    length = along.length
    if length < 1e-5:
        return
    bpy.ops.mesh.primitive_cylinder_add(vertices=14, radius=radius, depth=length)
    tube = bpy.context.active_object
    tube.rotation_mode = "QUATERNION"
    # to_track_quat aims the cylinder's local +Z down the bone. Doing this
    # with eulers means picking an order and discovering a gimbal case on
    # whichever frame happens to point straight up.
    tube.rotation_quaternion = along.to_track_quat("Z", "Y")
    tube.location = (start + end) * 0.5
    _flat(tube)
    tube.data.materials.append(material)
    parts.append(tube)


def _ball(at, radius: float, depth: float, material, parts: list) -> None:
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=16, ring_count=8, radius=radius,
        location=(at[0], depth, at[1]),
    )
    ball = bpy.context.active_object
    _flat(ball)
    ball.data.materials.append(material)
    parts.append(ball)


def build_figure(p: dict, material, gloves: bool = False) -> list:
    parts: list = []
    # A glove is a little bigger than the hand in it.
    hand = HAND_R * (1.3 if gloves else 1.0)
    far = DEPTH
    near = -DEPTH

    # Far limbs first so that, at the same depth cue, the draw order and the
    # geometry agree about which is behind.
    _bone(p["back_foot"], p["back_knee"], BONE_R, far, material, parts)
    _bone(p["back_knee"], p["hip"], BONE_R, far, material, parts)
    _ball(p["back_knee"], JOINT_R, far, material, parts)
    _ball(p["back_foot"], FOOT_R, far, material, parts)

    _bone(p["shoulder"], p["far_elbow"], BONE_R, far, material, parts)
    _bone(p["far_elbow"], p["far_hand"], BONE_R, far, material, parts)
    _ball(p["far_elbow"], JOINT_R, far, material, parts)
    _ball(p["far_hand"], hand, far, material, parts)
    far_hand = parts[-1]

    # Spine and head on the centre plane.
    _bone(p["hip"], p["shoulder"], SPINE_R, 0.0, material, parts)
    _ball(p["hip"], SPINE_R, 0.0, material, parts)
    _ball(p["shoulder"], SPINE_R, 0.0, material, parts)
    # A neck. Without it the head floats a clear gap above the shoulders -
    # which the first render did, and which reads as a decapitation rather
    # than as a stickman.
    _bone(p["shoulder"], p["head"], BONE_R, 0.0, material, parts)
    _ball(p["head"], HEAD_R, 0.0, material, parts)

    _bone(p["front_foot"], p["front_knee"], BONE_R, near, material, parts)
    _bone(p["front_knee"], p["hip"], BONE_R, near, material, parts)
    _ball(p["front_knee"], JOINT_R, near, material, parts)
    _ball(p["front_foot"], FOOT_R, near, material, parts)

    _bone(p["shoulder"], p["near_elbow"], BONE_R, near, material, parts)
    _bone(p["near_elbow"], p["near_hand"], BONE_R, near, material, parts)
    _ball(p["near_elbow"], JOINT_R, near, material, parts)
    _ball(p["near_hand"], hand, near, material, parts)
    if gloves:
        # Held out rather than hidden: the body still blocks a hand that is
        # behind it, it just renders as nothing.
        for part in parts:
            part.is_holdout = part not in (far_hand, parts[-1])
    return parts


# --------------------------------------------------------------------------
# scene
# --------------------------------------------------------------------------

def build_camera_and_lights() -> None:
    camera_data = bpy.data.cameras.new("cam")
    camera_data.type = "ORTHO"
    # Square tile, so either axis will do.
    camera_data.ortho_scale = max(TILE_METRES)
    camera = bpy.data.objects.new("cam", camera_data)
    # Centred on the tile, which is offset from the figure's origin because
    # he reaches forward and the origin is at his feet.
    centre_x = TILE_METRES[0] * 0.5 - ORIGIN_X
    camera.location = (centre_x, -8.0, TILE_METRES[1] * 0.5)
    camera.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    bpy.context.collection.objects.link(camera)
    bpy.context.scene.camera = camera

    # Same aim as the boulder and the scatter: the hillside is lit from the
    # upper left, and a figure lit from anywhere else looks cut out and
    # pasted on top of it.
    key_data = bpy.data.lights.new("key", type="AREA")
    key_data.energy = 600.0
    key_data.size = 5.0
    key = bpy.data.objects.new("key", key_data)
    key.location = (-2.6, -3.4, 3.6)
    key.rotation_euler = (math.radians(52.0), 0.0, math.radians(-42.0))
    bpy.context.collection.objects.link(key)

    fill_data = bpy.data.lights.new("fill", type="AREA")
    fill_data.energy = 140.0
    fill_data.size = 6.0
    fill_data.color = (0.62, 0.74, 0.95)
    fill = bpy.data.objects.new("fill", fill_data)
    fill.location = (3.0, -2.6, 0.9)
    fill.rotation_euler = (math.radians(100.0), 0.0, math.radians(58.0))
    bpy.context.collection.objects.link(fill)


def configure_render(outdir: str) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = SAMPLES
    scene.cycles.use_denoising = True
    scene.cycles.seed = 3
    scene.render.resolution_x = TILE[0]
    scene.render.resolution_y = TILE[1]
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = True
    os.makedirs(outdir, exist_ok=True)


def render_all(outdir: str, per_cycle: int, gloves: bool, only: str = "") -> list:
    material = _material(0.58)
    paths = []
    index = 0
    for cycle in CYCLES:
        if only and cycle != only:
            index += per_cycle
            continue
        for step in range(per_cycle):
            # Phase from step/per_cycle, NOT step/(per_cycle - 1): the last
            # frame must not repeat the first or the loop stutters once per
            # cycle, which is the classic way to make a walk limp.
            parts = build_figure(
                pose(cycle, step / float(per_cycle)), material, gloves)
            path = os.path.join(outdir, "frame_%03d.png" % index)
            bpy.context.scene.render.filepath = path
            bpy.ops.render.render(write_still=True)
            for obj in parts:
                bpy.data.objects.remove(obj, do_unlink=True)
            paths.append(path)
            index += 1
            print("  %s %d/%d" % (cycle, step + 1, per_cycle), flush=True)
    return paths


def main() -> int:
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    outdir = args[0] if args else "climber_frames"
    # Second argument trims the run for a smoke test of the Blender API,
    # which is version-sensitive and not worth 48 renders to discover.
    per_cycle = int(args[1]) if len(args) > 1 else FRAMES_PER_CYCLE

    clear_scene()
    build_camera_and_lights()
    configure_render(outdir)
    paths = render_all(outdir, per_cycle, "gloves" in args,
                       next((a for a in args if a in CYCLES), ""))

    print("RENDERED %d frames into %s" % (len(paths), outdir))
    print("CYCLES=%s FRAMES_PER_CYCLE=%d TILE=%dx%d COLUMNS=%d" % (
        ",".join(CYCLES), per_cycle, TILE[0], TILE[1], COLUMNS))
    # Only the push cycle grips the rock, so only it is measured against the
    # rock. Printing rest's grip points too was actively misleading: they
    # were a quarter of a metre off the stone and the pose does not use them.
    centre = (ROCK_RADIUS + BACK_OFF, ROCK_RADIUS)
    shoulder = shoulder_at(1.0)
    for aim, which in ((NEAR_AIM, "near"), (FAR_AIM, "far ")):
        hx, hy = hand_target(1.0, aim)
        off = math.hypot(centre[0] - hx, centre[1] - hy) - ROCK_RADIUS
        print("push %s hand=%.3f,%.3f  ahead of shoulder=%+.3f  "
              "surface offset=%+.3f m (negative = into the rock)"
              % (which, hx, hy, hx - shoulder[0], off))
    print("TILE_METRES=%.2fx%.2f ORIGIN_X=%.2f BACK_OFF=%.2f" % (
        TILE_METRES[0], TILE_METRES[1], ORIGIN_X, BACK_OFF))
    return 0


if __name__ == "__main__":
    sys.exit(main())
