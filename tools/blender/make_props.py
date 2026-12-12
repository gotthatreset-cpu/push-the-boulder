"""Model the company he keeps: the five helpers, the camps and the summit.

    blender --background --python tools/blender/make_props.py -- <kind> <outdir>

<kind> is "walkers" or "props".

    walkers  sixteen 192 px tiles: the goat's walk in 0-7, a villager's in 8-15.
             Both face up-hill (right) and lean into a rope.
    props    five 512 x 320 tiles: camp, summit, pulley, arm, rocket.

UNLIKE THE OTHER SHEETS THESE ARE IN COLOUR. Those are grey because one sheet
serves every zone or every boulder; a goat is the same goat everywhere.

The camera, lights and crop-at-the-ground rule are make_scatter.py's. The
metres each tile covers are printed at the end and must match
scripts/game2d/helper_crew.gd and camp_view.gd.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip
from mathutils import Vector  # type: ignore

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_scatter as base  # noqa: E402

WALKER_TILE, WALKER_METRES = (192, 192), 1.9
PROP_TILE, PROP_METRES = (512, 320), 3.84
PARTS = []
MATERIALS = {}

WOOD, ROPE, IRON = "6b4a2c", "c2a36b", "5b6470"


def paint(obj, colour, roughness=0.85, glow=0.0):
    """`colour` is the sRGB hex it should come out as, near enough."""
    key = (colour, roughness, glow)
    if key not in MATERIALS:
        material = base._material(colour, 0.5, roughness)
        node = material.node_tree.nodes["Principled BSDF"]
        rgb = [(int(colour[i:i + 2], 16) / 255.0) ** 2.2 for i in (0, 2, 4)]
        node.inputs["Base Color"].default_value = (*rgb, 1.0)
        if glow:
            base._set_if_present(node, "Emission Color", (*rgb, 1.0))
            base._set_if_present(node, "Emission Strength", glow)
        MATERIALS[key] = material
    obj.data.materials.append(MATERIALS[key])
    base._flat_shade(obj)
    PARTS.append(obj)
    return obj


def rod(a, b, radius, colour, end=None, sides=8, roughness=0.85):
    """A round bar from a to b, tapering to `end` if it is given."""
    a, b = Vector(a), Vector(b)
    along = b - a
    bpy.ops.mesh.primitive_cone_add(
        vertices=sides, radius1=radius, radius2=radius if end is None else end,
        depth=along.length, location=(a + b) / 2.0)
    obj = bpy.context.active_object
    obj.rotation_euler = along.to_track_quat("Z", "Y").to_euler()
    return paint(obj, colour, roughness)


def ball(at, size, colour, stretch=(1, 1, 1), turn=0.0, detail=2):
    bpy.ops.mesh.primitive_ico_sphere_add(
        subdivisions=detail, radius=size, location=at)
    obj = bpy.context.active_object
    obj.scale = stretch
    obj.rotation_euler = (0.0, turn, 0.0)
    return paint(obj, colour)


def block(at, size, colour, turn=0.0, roughness=0.85):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=at)
    obj = bpy.context.active_object
    obj.scale = size
    obj.rotation_euler = (0.0, turn, 0.0)
    return paint(obj, colour, roughness)


def wheel(at, radius, width, colour, roughness=0.85, sides=18):
    return rod((at[0], at[1] - width / 2, at[2]), (at[0], at[1] + width / 2, at[2]),
               radius, colour, sides=sides, roughness=roughness)


def sheet_of(points, faces, colour):
    mesh = bpy.data.meshes.new("cloth")
    mesh.from_pydata(points, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("cloth", mesh)
    bpy.context.collection.objects.link(obj)
    return paint(obj, colour)


# ------------------------------------------------------------------- walkers

def leg(hip, t, reach, length, radius, colour, knee_forward):
    """Two bones from the hip to a foot going round: back along the ground for
    half the cycle, then lifted and brought forward."""
    t %= 1.0
    if t < 0.5:
        x, z = reach * (1.0 - 4.0 * t), 0.0
    else:
        s = (t - 0.5) * 2.0
        x, z = reach * (2.0 * s - 1.0), math.sin(s * math.pi) * length * 0.22
    foot = Vector((hip[0] + x, hip[1], z + radius))
    top = Vector(hip)
    gap = foot - top
    dist = min(gap.length, length * 0.999)
    bend = math.sqrt(max((length / 2) ** 2 - (dist / 2) ** 2, 0.0))
    side = Vector((gap.z, 0.0, -gap.x)).normalized() * (1 if knee_forward else -1)
    if (side.x > 0) != knee_forward:
        side = -side
    knee = top + gap * 0.5 + side * bend
    rod(top, knee, radius * 1.25, colour, radius)
    rod(knee, foot, radius, colour, radius * 0.8)
    ball(knee, radius * 1.05, colour)
    return foot


def goat(t):
    coat, dark, horn = "d9d2c3", "8a7f70", "4c4238"
    dip = 0.018 * math.cos(t * math.tau * 2)
    chest = 0.60 + dip
    for k, (x, y, phase, knees) in enumerate((
            (0.26, 0.10, 0.0, True), (-0.30, 0.10, 0.5, False),
            (0.26, -0.10, 0.5, True), (-0.30, -0.10, 0.0, False))):
        foot = leg((x, y, chest - 0.06), t + phase, 0.16, 0.56, 0.035,
                   dark if y > 0 else coat, knees)
        block((foot.x + 0.01, y, foot.z - 0.012), (0.085, 0.06, 0.05), horn)
    ball((-0.02, 0.0, chest + 0.06), 0.25, coat, (1.65, 0.75, 0.92))
    ball((0.27, 0.0, chest + 0.08), 0.19, coat, (1.0, 0.8, 1.05))
    nod = 0.03 * math.sin(t * math.tau * 2)
    head = Vector((0.63, 0.0, chest + 0.27 + nod))
    rod((0.34, 0, chest + 0.12), head, 0.12, coat, 0.085)
    ball(head, 0.105, coat, (1.25, 0.8, 0.9), 0.35)
    ball(head + Vector((0.12, 0, -0.055)), 0.062, dark, (1.2, 0.9, 0.8), 0.4)
    rod(head + Vector((0.07, 0, -0.10)), head + Vector((0.05, 0, -0.22)),
        0.030, coat, 0.004)
    ball(head + Vector((0.055, -0.085, 0.03)), 0.014, "1c1814")
    for y in (-0.045, 0.045):
        tip = head + Vector((-0.02, y, 0.07))
        for step in range(4):
            angle = 1.9 + step * 0.48
            nxt = tip + Vector((math.cos(angle) * 0.085, y * 0.25,
                                math.sin(angle) * 0.085))
            rod(tip, nxt, 0.028 - step * 0.006, horn, 0.022 - step * 0.006)
            tip = nxt
        rod(head + Vector((-0.06, y * 1.5, 0.02)),
            head + Vector((-0.15, y * 3.2, -0.01)), 0.03, dark, 0.008)
    rod((-0.40, 0, chest + 0.14), (-0.50, 0, chest + 0.25), 0.035, coat, 0.01)
    # The harness the rope is tied to.
    for x in (0.13, 0.20):
        rod((x, 0, chest - 0.17), (x - 0.03, 0, chest + 0.305), 0.012, "a33b2a")
    wheel((0.16, 0, chest + 0.07), 0.262, 0.03, "a33b2a").scale = (1, 1, 1)
    PARTS[-1].hide_render = True
    block((0.12, 0, chest + 0.29), (0.20, 0.22, 0.05), "a33b2a")


def villager(t):
    """Built like the climber, so they are plainly the same sort of people,
    with a hat and a tunic so they are plainly not him."""
    body, tunic, hat = "b98a5e", "3f7a6b", "c9a24a"
    lean = math.radians(30)
    bob = 0.02 * math.cos(t * math.tau * 2)
    hip = Vector((-0.12, 0.0, 0.76 + bob))
    up = Vector((math.sin(lean), 0.0, math.cos(lean)))
    neck = hip + up * 0.56
    leg((hip.x, 0.06, hip.z), t, 0.27, 0.82, 0.042, body, True)
    leg((hip.x, -0.06, hip.z), t + 0.5, 0.27, 0.82, 0.042, body, True)
    rod(hip - up * 0.16, neck - up * 0.03, 0.155, tunic, 0.085, sides=9)
    rod(hip + up * 0.09, hip + up * 0.14, 0.125, "2b4f46", 0.12, sides=9)
    head = neck + up * 0.17
    rod(neck - up * 0.05, head, 0.04, body)
    ball(head, 0.115, body)
    wheel_at = head + up * 0.055
    rod(wheel_at, wheel_at + up * 0.02, 0.20, hat, sides=12)
    rod(wheel_at, wheel_at + up * 0.12, 0.11, hat, 0.08, sides=12)
    # Both hands on a rope over the near shoulder.
    hold = neck + Vector((0.20, -0.10, -0.12))
    for y in (0.09, -0.09):
        shoulder = neck + Vector((0.0, y, -0.06))
        elbow = shoulder + Vector((0.06, 0.0, -0.24))
        rod(shoulder, elbow, 0.036, body)
        rod(elbow, hold + Vector((0, y * 0.3, 0)), 0.033, body)
        ball(elbow, 0.036, body)
    ball(hold, 0.05, body)
    rod(hold + Vector((0.07, 0, -0.10)), hold, 0.018, ROPE)
    rod(hold, neck + Vector((-0.05, -0.11, 0.03)), 0.018, ROPE)
    rod(neck + Vector((-0.05, -0.11, 0.03)), neck + Vector((-0.34, -0.08, -0.05)),
        0.018, ROPE)


# --------------------------------------------------------------------- props

def camp():
    canvas, shade = "c4653a", "8f4527"
    # An A-frame tent, seen a little from the front so the doorway shows.
    near, far = -0.55, 0.75
    l, r, top = (-1.72, -0.22, 1.12)
    ridge = (l + r) / 2
    points = [(l, near, 0), (r, near, 0), (ridge, near, top),
              (l + 0.18, far, 0), (r + 0.18, far, 0), (ridge + 0.18, far, top)]
    sheet_of(points, [(0, 2, 5, 3), (1, 4, 5, 2)], canvas)
    mid = ridge
    sheet_of([(l, near, 0), (mid - 0.18, near, 0), (ridge, near, top),
              (mid + 0.20, near, 0), (r, near, 0)], [(0, 1, 2), (2, 3, 4)], canvas)
    sheet_of([(mid - 0.2, near + 0.05, 0), (mid + 0.22, near + 0.05, 0),
              (ridge, near + 0.05, top - 0.03)], [(0, 1, 2)], "2a1a14")
    rod((ridge, near - 0.01, 0), (ridge, near - 0.01, top + 0.10), 0.022, WOOD)
    rod((l - 0.2, near, 0), (ridge, near, top), 0.008, ROPE)
    rod((r + 0.2, near, 0), (ridge, near, top), 0.008, ROPE)
    block(((l + r) / 2, near - 0.03, 0.03), (1.5, 0.03, 0.06), shade)
    # The fire: stones, logs, and flames the engine flickers over.
    fx = 0.62
    for k in range(9):
        a = k * math.tau / 9
        ball((fx + math.cos(a) * 0.30, -0.3 + math.sin(a) * 0.22, 0.04), 0.085,
             "77726b", (1, 1, 0.8), k)
    for a in (-0.5, 0.45):
        rod((fx - 0.24, -0.3, 0.08 + a * 0.08), (fx + 0.24, -0.3, 0.12 - a * 0.16),
            0.045, WOOD)
    for x, h, w, c in ((0.0, 0.46, 0.15, "f08a24"), (-0.10, 0.28, 0.10, "e8641c"),
                       (0.11, 0.32, 0.10, "e8641c"), (0.01, 0.26, 0.085, "ffd75e")):
        rod((fx + x, -0.32 - (0.08 if c == "ffd75e" else 0), 0.08),
            (fx + x * 0.6, -0.32 - (0.08 if c == "ffd75e" else 0), 0.08 + h),
            w, c, 0.0, sides=7)
        MATERIALS[(c, 0.85, 0.0)] = MATERIALS[(c, 0.85, 0.0)]
        node = MATERIALS[(c, 0.85, 0.0)].node_tree.nodes["Principled BSDF"]
        base._set_if_present(node, "Emission Color",
                             node.inputs["Base Color"].default_value)
        base._set_if_present(node, "Emission Strength", 1.6)
    # Something to sit on, and the flag that says whose camp it is.
    rod((1.08, -0.35, 0.12), (1.52, -0.05, 0.12), 0.12, WOOD, sides=9)
    rod((1.62, 0.2, 0), (1.62, 0.2, 1.95), 0.028, "8b8378")
    sheet_of([(1.62, 0.2, 1.92), (1.62, 0.2, 1.50), (1.12, 0.14, 1.76)],
             [(0, 1, 2)], "e7d9a8")


def summit():
    rng = random.Random(8)
    # A cairn: flat stones, smaller as they go up.
    z = 0.0
    for k in range(6):
        size = 0.52 - k * 0.075
        ball((rng.uniform(-0.04, 0.04), 0, z + size * 0.22), size, "8d8880" if k % 2
             else "a39c92", (1.0, 0.8, 0.42), rng.uniform(-0.1, 0.1))
        z += size * 0.52
    for x in (-0.66, 0.62, 0.86):
        ball((x, -0.1, 0.05), rng.uniform(0.12, 0.19), "8d8880", (1, 1, 0.8), x)
    rod((0.02, 0.0, 0.9), (0.05, 0.0, 2.34), 0.032, "d8d2c4")
    ball((0.05, 0, 2.35), 0.05, "e2b23c")
    flag = []
    faces = []
    steps = 8
    for k in range(steps + 1):
        s = k / steps
        x = 0.06 + s * 0.98
        wave = 0.055 * math.sin(s * 7.0) * s
        flag += [(x, wave * 2, 2.28 + wave), (x, wave * 2, 1.72 + wave + 0.02 * s)]
        if k:
            a = k * 2
            faces.append((a - 2, a, a + 1, a - 1))
    sheet_of(flag, faces, "c2382b")


def pulley():
    """Three legs, a wheel between them, and a winch."""
    top = (0.0, 0.0, 1.95)
    for foot in ((-0.62, -0.35, 0.0), (0.62, -0.35, 0.0), (0.05, 0.6, 0.0)):
        rod(foot, top, 0.05, WOOD, 0.04)
    rod((-0.42, -0.24, 0.68), (0.42, -0.24, 0.68), 0.035, WOOD)
    ball(top, 0.09, IRON)
    rod(top, (0, 0, 1.62), 0.02, IRON)
    wheel((0, -0.02, 1.42), 0.23, 0.10, IRON, 0.4)
    wheel((0, -0.06, 1.42), 0.17, 0.12, WOOD)
    wheel((0, -0.12, 1.42), 0.045, 0.06, "c9a24a", 0.3)
    wheel((0.0, -0.22, 0.50), 0.20, 0.34, ROPE, sides=14)
    for y in (-0.42, -0.04):
        wheel((0.0, y, 0.50), 0.27, 0.04, WOOD)
    rod((0.0, -0.46, 0.50), (0.30, -0.46, 0.66), 0.022, IRON)
    rod((0.30, -0.56, 0.66), (0.30, -0.40, 0.66), 0.028, WOOD)
    rod((0.18, -0.1, 0.52), (0.22, -0.06, 1.42), 0.016, ROPE)


def arm():
    """A cart with an engine on it and one very large arm, pushing right."""
    yellow, dark = "d09a2c", "3b4048"
    block((-1.12, 0, 0.42), (1.15, 0.62, 0.20), yellow)
    for x in (-1.52, -0.74):
        wheel((x, -0.36, 0.22), 0.22, 0.12, "25282d")
        wheel((x, -0.43, 0.22), 0.10, 0.04, IRON, 0.4)
    block((-1.42, 0, 0.74), (0.46, 0.5, 0.46), dark)
    for k in range(3):
        block((-1.42, -0.26, 0.62 + k * 0.11), (0.34, 0.02, 0.04), "15171a")
    rod((-1.56, 0.1, 0.95), (-1.56, 0.1, 1.38), 0.05, IRON)
    shoulder, elbow, wrist = (-0.86, -0.05, 0.62), (-0.48, -0.05, 1.78), (1.18, -0.05, 1.62)
    wheel(shoulder, 0.17, 0.36, dark)
    rod(shoulder, elbow, 0.12, yellow, 0.10, sides=6)
    wheel(elbow, 0.14, 0.32, dark)
    rod(elbow, (0.34, -0.05, 1.70), 0.11, yellow, sides=6)
    rod((0.30, -0.05, 1.704), wrist, 0.065, "c8ced6", sides=10, roughness=0.3)
    rod((-0.62, -0.2, 0.86), (-0.02, -0.2, 1.62), 0.04, "c8ced6", roughness=0.3)
    rod((-0.62, -0.2, 0.86), (-0.36, -0.2, 1.19), 0.065, dark)
    wheel(wrist, 0.09, 0.22, dark)
    block((1.30, -0.05, 1.60), (0.12, 0.42, 0.52), dark, 0.12)
    block((1.37, -0.05, 1.59), (0.05, 0.46, 0.58), "8a2f22", 0.12)


def rocket():
    """Lying on its side, nose up-hill, centred in the tile."""
    z, red, white = 1.2, "c2382b", "e4e0d6"
    for y, size in ((0.18, 0.8), (-0.12, 1.0)):
        r = 0.21 * size
        rod((-0.62 * size, y, z), (0.42 * size, y, z), r, white, sides=12)
        rod((0.42 * size, y, z), (0.88 * size, y, z), r, red, 0.0, sides=12)
        rod((-0.10, y, z), (0.0, y, z), r * 1.03, red, sides=12)
        rod((-0.62 * size, y, z), (-0.80 * size, y, z), r * 0.55, "3b4048", r * 0.85,
            sides=12)
        for up in (1, -1):
            sheet_of([(-0.60 * size, y, z + up * r * 0.9),
                      (-0.22 * size, y, z + up * r * 0.9),
                      (-0.74 * size, y, z + up * r * 2.0)], [(0, 1, 2)], red)
        wheel((0.18 * size, y - r * 0.92, z), 0.075 * size, 0.06, "6fb1d6", 0.2)


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) < 2 or args[0] not in ("walkers", "props"):
        print(__doc__)
        return 2
    kind, outdir = args[0], args[1]
    if kind == "walkers":
        tile, width = WALKER_TILE, WALKER_METRES
        jobs = [lambda t=k / 8: goat(t) for k in range(8)]
        jobs += [lambda t=k / 8: villager(t) for k in range(8)]
    else:
        tile, width = PROP_TILE, PROP_METRES
        jobs = [camp, summit, pulley, arm, rocket]
    height = width * tile[1] / tile[0]
    base.clear_scene()
    base.build_camera_and_lights(max(width, height), height)
    base.configure_render(outdir, tile)
    # These are coloured, so they get the light as it is and not a film curve.
    bpy.context.scene.view_settings.view_transform = "Standard"
    for index, job in enumerate(jobs):
        job()
        bpy.context.scene.render.filepath = os.path.join(
            outdir, "frame_%02d.png" % index)
        bpy.ops.render.render(write_still=True)
        base._delete(list(PARTS))
        PARTS.clear()
    print("RENDERED %d %s  tile=%s  metres=%.3fx%.3f"
          % (len(jobs), kind, tile, width, height))
    return 0


if __name__ == "__main__":
    sys.exit(main())
