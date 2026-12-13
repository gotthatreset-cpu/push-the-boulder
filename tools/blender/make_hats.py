"""Model the hats he can wear.

    blender --background --python tools/blender/make_hats.py -- <outdir>
    python tools/blender/pack_sheet.py <outdir> assets/sprites/hats.png 4

One 192 px tile each, IN COLOUR, 1 m square, with the middle of his head at
HEAD. He faces right. The order is HATS at the bottom, and "picture" in
data/cosmetics.json counts along it.

His head is in the scene but held out: it hides what is behind it and is not
drawn, so a brim goes round him. The game lays the hat on whatever head the
climber's own sheet has (Outfit.head_at), so nothing here knows how he moves.
"""

import math
import os
import sys

import bpy  # type: ignore  # provided by Blender, not pip
from mathutils import Vector  # type: ignore

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_icons as icons  # noqa: E402
import make_scatter as base  # noqa: E402
from make_props import PARTS, ball, rod  # noqa: E402

TILE = 192
HEAD = (0.0, 0.40)     # the head's middle: half way across, 0.40 m up the tile
R = 1.78 * 0.072       # Climber's head


def at(x, z, y=0.0):
    """A place on him, measured in head radii from the middle of his head."""
    return (HEAD[0] + x * R, y * R, HEAD[1] + z * R)


def band(low, high, wide, colour, top=None, sides=16, roughness=0.85):
    return rod(at(0, low), at(0, high), wide * R, colour,
               (wide if top is None else top) * R, sides, roughness)


def dome(z, wide, colour):
    """The top half of a ball."""
    cap = ball(at(0, z), wide * R, colour)
    for vertex in cap.data.vertices:
        vertex.co.z = max(vertex.co.z, -0.01 * R)


def bobble():
    band(0.18, 0.62, 1.16, "f4f1ea")
    for low, high, wide, top, colour in ((0.60, 0.92, 1.08, 1.00, "d8402f"),
                                         (0.92, 1.18, 1.00, 0.78, "f4f1ea"),
                                         (1.18, 1.46, 0.78, 0.36, "d8402f")):
        band(low, high, wide, colour, top)
    ball(at(0, 1.62), 0.34 * R, "f4f1ea")


def straw():
    band(0.40, 0.50, 2.05, "e3bd62", 1.95, 20)
    band(0.50, 1.22, 1.06, "eecb74", 0.86)
    band(0.52, 0.74, 1.10, "b5402f", 1.06)


def miner():
    dome(0.28, 1.16, "f2b51f")
    band(0.22, 0.34, 1.34, "d69a12", 1.28, 20)
    rod(at(0.95, 0.72), at(1.38, 0.78), 0.34 * R, "4b5260", 0.40 * R, 12)
    icons.lit(rod(at(1.36, 0.78), at(1.46, 0.79), 0.35 * R, "fff3b8", 0.35 * R, 12),
              "fff3b8", 3.0)


def viking():
    dome(0.26, 1.15, "98a3b3")
    band(0.18, 0.46, 1.22, "c08a35", 1.20)
    rod(at(0, 1.25), at(0, 1.62), 0.16 * R, "c08a35", 0.02)
    for s, y in ((-1, 0.2), (1, -0.3)):
        points = [(0.95, 0.55), (1.50, 0.72), (1.86, 1.18), (1.84, 1.78)]
        for k, (a, b) in enumerate(zip(points, points[1:])):
            rod(at(s * a[0], a[1], y), at(s * b[0], b[1], y), (0.33 - k * 0.09) * R,
                "f3ead2", (0.24 - k * 0.11) * R)


def top_hat():
    band(0.50, 0.62, 1.72, "2b2740", 1.66, 20)
    band(0.60, 1.95, 1.00, "39345a", 1.12)
    band(0.64, 0.94, 1.04, "a656d8", 1.05)


def crown():
    band(0.48, 0.90, 1.08, "f5bf2c", 1.12, 12, 0.3)
    for k in range(8):
        a = k * math.tau / 8 + 0.2
        x, y = math.cos(a) * 1.06, math.sin(a) * 1.06
        rod(at(x, 0.86, y), at(x * 1.10, 1.52, y * 1.10), 0.31 * R, "f5bf2c", 0.02, 4, 0.3)
        ball(at(x * 1.10, 1.55, y * 1.10), 0.12 * R, "fff0b8")
    for k in range(5):
        a = math.radians(-150 + k * 30)
        ball(at(math.cos(a) * 1.12, 0.68, math.sin(a) * 1.12), 0.16 * R,
             ("e0403a", "4c9be8", "5ec46a")[k % 3])


def wizard():
    band(0.40, 0.50, 1.90, "3b4fb8", 1.80, 20)
    band(0.48, 1.40, 1.06, "4a62d8", 0.62)
    rod(at(0, 1.38), at(-0.30, 2.20), 0.63 * R, "4a62d8", 0.26 * R)
    rod(at(-0.30, 2.16), at(-0.85, 2.50), 0.27 * R, "4a62d8", 0.02)
    band(0.50, 0.74, 1.08, "f2c43a", 1.02)
    for x, z, size in ((0.35, 1.02, 0.26), (-0.30, 1.36, 0.20), (0.02, 1.80, 0.17)):
        icons.star((HEAD[0] + x * R, HEAD[1] + z * R), size * R, "ffe27a", -1.15 * R, 0.10 * R)


def halo():
    for k in range(24):
        a, b = k * math.tau / 24, (k + 1) * math.tau / 24
        icons.lit(rod(at(math.cos(a) * 1.05, 1.62 + math.sin(a) * 0.14, math.sin(a) * 1.05),
                      at(math.cos(b) * 1.05, 1.62 + math.sin(b) * 0.14, math.sin(b) * 1.05),
                      0.15 * R, "ffe98a", sides=8), "ffe98a", 1.1)


HATS = (bobble, straw, miner, viking, top_hat, crown, wizard, halo)


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not args:
        print(__doc__)
        return 2
    base.clear_scene()
    base.build_camera_and_lights(1.0, 1.0)
    icons.light_for_icons()
    base.configure_render(args[0], (TILE, TILE))
    bpy.context.scene.cycles.samples = 32
    bpy.context.scene.view_settings.view_transform = "Standard"
    # Looked at from a little above, so a brim is an ellipse and not a line.
    camera = bpy.context.scene.camera
    tilt = math.radians(13)
    middle = Vector((0, 0, 0.5))
    pivot = Vector((HEAD[0], 0, HEAD[1]))
    away = Vector((0, -math.cos(tilt), math.sin(tilt)))
    up = Vector((0, math.sin(tilt), math.cos(tilt)))
    camera.location = pivot + up * (middle.z - pivot.z) + away * 6.0
    camera.rotation_euler = (math.radians(90) - tilt, 0, 0)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=R * 0.99, location=at(0, 0))
    bpy.context.active_object.is_holdout = True
    for index, job in enumerate(HATS):
        job()
        bpy.context.scene.render.filepath = os.path.join(args[0], "hat_%02d.png" % index)
        bpy.ops.render.render(write_still=True)
        base._delete(list(PARTS))
        PARTS.clear()
    print("RENDERED %s" % " ".join(h.__name__ for h in HATS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
