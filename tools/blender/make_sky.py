"""Model the two things you can see from Space Ascent: the Earth and the Moon.

    blender --background --python tools/blender/make_sky.py -- <outdir>

Writes earth.png (1024 px) and moon.png (320 px), each filling its picture.
IN COLOUR, and lit from the upper left like everything on the mountain.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip
from mathutils import Vector, noise  # type: ignore

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_scatter as base  # noqa: E402


def tone(obj, name, hexed, roughness=0.9):
    material = base._material(name, 0.5, roughness)
    rgb = [(int(hexed[i:i + 2], 16) / 255.0) ** 2.2 for i in (0, 2, 4)]
    material.node_tree.nodes["Principled BSDF"].inputs["Base Color"] \
        .default_value = (*rgb, 1.0)
    obj.data.materials.append(material)


def globe(detail, radius=1.0):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=radius)
    obj = bpy.context.active_object
    base._flat_shade(obj)
    return obj


def height(p, scale, seed):
    return noise.fractal(Vector(p) * scale + Vector((seed, 0, 0)), 0.9, 2.1, 5)


def earth():
    world = globe(6)
    for name, colour in (("deep", "1f5f9e"), ("shallow", "3f8fc0"), ("sand", "c9b27c"),
                         ("green", "5c8a45"), ("wood", "3f6e3a"), ("rock", "8a7a62"),
                         ("ice", "eef4f8")):
        tone(world, name, colour)
    for v in world.data.vertices:
        h = height(v.co.normalized(), 1.5, 7.3)
        v.co = v.co.normalized() * (1.0 + max(h - 0.04, 0.0) * 0.05)
    for f in world.data.polygons:
        n = f.center.normalized()
        h = height(n, 1.5, 7.3)
        if abs(n.z) > 0.86 + 0.10 * noise.noise(n * 5.0):
            k = 6
        elif h < -0.03:
            k = 0
        elif h < 0.04:
            k = 1
        else:
            k = 2 if h < 0.07 else 3 if h < 0.22 else 4 if h < 0.36 else 5
        f.material_index = k
    cover = globe(6, 1.03)
    tone(cover, "cloud", "ffffff", 1.0)
    keep = [height((f.center.normalized().x * 1.0, f.center.normalized().y,
                    f.center.normalized().z * 2.6), 1.7, 41.0) > 0.27
            for f in cover.data.polygons]
    points = [tuple(v.co) for v in cover.data.vertices]
    faces = [tuple(f.vertices) for f, k in zip(cover.data.polygons, keep) if k]
    mesh = bpy.data.meshes.new("cover")
    mesh.from_pydata(points, [], faces)
    mesh.update()
    cover.data = mesh
    tone(cover, "cloud2", "ffffff", 1.0)
    return [world, cover]


def moon():
    rng = random.Random(12)
    ball = globe(5)
    for name, colour in (("dark", "8f8d8c"), ("mid", "b4b1ac"), ("pale", "cfccc5")):
        tone(ball, name, colour)
    pits = []
    for _ in range(46):
        d = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))).normalized()
        pits.append((d, rng.choice((0.09, 0.12, 0.16, 0.24, 0.32))))
    for v in ball.data.vertices:
        n, dip = v.co.normalized(), 0.0
        for d, r in pits:
            away = (n - d).length / r
            if away < 1.0:
                dip -= 0.16 * r * (1.0 - away ** 2)
            elif away < 1.25:
                dip += 0.10 * r * (1.25 - away)
        v.co = n * (1.0 + dip)
    for f in ball.data.polygons:
        h = height(f.center.normalized(), 1.3, 3.0) + rng.uniform(-0.05, 0.05)
        f.material_index = 0 if h < -0.10 else 1 if h < 0.12 else 2
    return [ball]


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not args:
        print(__doc__)
        return 2
    base.clear_scene()
    base.build_camera_and_lights(2.08, 0.0)
    for obj in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(obj, do_unlink=True)
    data = bpy.data.lights.new("sun", type="SUN")
    data.energy, data.angle = 3.3, 0.02
    sun = bpy.data.objects.new("sun", data)
    sun.rotation_euler = (math.radians(48), 0.0, math.radians(-40))
    bpy.context.collection.objects.link(sun)
    for name, size in (("earth", 1024), ("moon", 320)):
        base.configure_render(args[0], (size, size))
        bpy.context.scene.view_settings.view_transform = "Standard"
        parts = globals()[name]()
        bpy.context.scene.render.filepath = os.path.join(args[0], name + ".png")
        bpy.ops.render.render(write_still=True)
        base._delete(parts)
        print("RENDERED", name, size)
    return 0


if __name__ == "__main__":
    sys.exit(main())
