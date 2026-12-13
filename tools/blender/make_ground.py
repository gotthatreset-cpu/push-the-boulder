"""Model what the mountain is made of: two walls of earth that tile.

    blender --background --python tools/blender/make_ground.py -- <kind> <outdir>

<kind> is "soil" (lumpy earth with stones in it) or "rock" (broken strata).

Each is ONE 1536 x 768 picture, 12 m of hill by 6 m of depth, seen square on.
It repeats in both directions without a seam, because the mesh does: every
height comes off a grid that wraps, and the mesh runs on past the frame so the
light at one edge is the light at the other. That is also why the lights here
are suns and not make_scatter.py's area lamps, which fade across a wall. They
shine from the same upper left.

Grey, like the rest of the hill: terrain_view.gd supplies the colour.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_scatter as base  # noqa: E402

TILE, WIDE, DEEP = (1536, 768), 12.0, 6.0
SPARE = 1.5  # metres of wall past the frame on every side
TONES = 7


def waves(rng, count, low, high):
    """Smooth noise that repeats every WIDE by DEEP metres."""
    parts = []
    for _ in range(count):
        a, b = rng.randint(-high, high), rng.randint(-high // 2, high // 2)
        if abs(a) + 2 * abs(b) < low:
            a = low
        parts.append((a, b, rng.uniform(0, math.tau), 1.0 / math.hypot(a, 2 * b)))
    total = sum(p[3] for p in parts)

    def at(x, z):
        return sum(w * math.cos(math.tau * (a * x / WIDE + b * z / DEEP) + p)
                   for a, b, p, w in parts) / total
    return at


def sun(name, strength, tilt, turn, colour=(1, 1, 1)):
    data = bpy.data.lights.new(name, type="SUN")
    data.energy, data.angle, data.color = strength, 0.25, colour
    obj = bpy.data.objects.new(name, data)
    obj.rotation_euler = (math.radians(tilt), 0.0, math.radians(turn))
    bpy.context.collection.objects.link(obj)


def wall(rng, nx, nz, relief, jitter, tone_of, greys):
    """A sheet of triangles facing the camera, `relief(x, z)` metres proud."""
    sx, sz = WIDE / nx, DEEP / nz
    push = {(i, j): (rng.uniform(-jitter, jitter) * sx,
                     rng.uniform(-jitter, jitter) * sz,
                     rng.uniform(-0.5, 0.5))
            for i in range(nx) for j in range(nz)}
    tone = {(i, j, k): rng.random()
            for i in range(nx) for j in range(nz) for k in range(2)}
    mi, mj = math.ceil(SPARE / sx), math.ceil(SPARE / sz)
    verts, faces, tones, index = [], [], [], {}
    for i in range(-mi, nx + mi + 1):
        for j in range(-mj, nz + mj + 1):
            dx, dz, dy = push[(i % nx, j % nz)]
            x, z = i * sx + dx, j * sz + dz
            index[(i, j)] = len(verts)
            verts.append((x - WIDE / 2, -relief(x, z, dy), z))
    for i in range(-mi, nx + mi):
        for j in range(-mj, nz + mj):
            a, b = index[(i, j)], index[(i + 1, j)]
            c, d = index[(i + 1, j + 1)], index[(i, j + 1)]
            halves = ((a, b, c), (a, c, d)) if (i % nx + j % nz) % 2 \
                else ((a, b, d), (b, c, d))
            for k, face in enumerate(halves):
                faces.append(face)
                x = sum(verts[v][0] for v in face) / 3 + WIDE / 2
                z = sum(verts[v][2] for v in face) / 3
                tones.append(tone_of(x, z, tone[(i % nx, j % nz, k)]))
    mesh = bpy.data.meshes.new("wall")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("wall", mesh)
    bpy.context.collection.objects.link(obj)
    for k in range(TONES):
        obj.data.materials.append(base._material(
            "tone%d" % k, greys[0] + (greys[1] - greys[0]) * k / (TONES - 1), 0.95))
    for polygon, t in zip(mesh.polygons, tones):
        polygon.material_index = max(0, min(TONES - 1, int(t * TONES)))
    base._flat_shade(obj)


def soil(rng):
    lumps, fine, bands = waves(rng, 9, 2, 6), waves(rng, 9, 9, 18), waves(rng, 6, 3, 5)
    wall(rng, 48, 28,
         lambda x, z, r: 0.20 * lumps(x, z) + 0.10 * fine(x, z) + 0.055 * r,
         0.34, lambda x, z, r: 0.5 + 0.40 * bands(x, z) + 0.75 * (r - 0.5),
         (0.20, 0.36))
    pale = [base._material("stone%d" % k, g, 0.9) for k, g in
            enumerate((0.34, 0.46, 0.60))]
    placed = []
    for _ in range(900):
        size = rng.choice((0.07, 0.09, 0.12, 0.12, 0.17, 0.24, 0.34))
        x, z = rng.uniform(0, WIDE), rng.uniform(0, DEEP)
        clear = all(math.hypot((x - a + WIDE / 2) % WIDE - WIDE / 2,
                               (z - b + DEEP / 2) % DEEP - DEEP / 2) > (size + s) * 1.7
                    for a, b, s in placed)
        if not clear or len(placed) >= 62:
            continue
        placed.append((x, z, size))
        turn, seed, grey = rng.uniform(0, math.tau), rng.random(), rng.choice(pale)
        shape = (rng.uniform(1.0, 1.45), 0.7, rng.uniform(0.62, 0.9))
        for ox in (-WIDE, 0, WIDE):
            for oz in (-DEEP, 0, DEEP):
                if not (-SPARE < x + ox < WIDE + SPARE
                        and -SPARE < z + oz < DEEP + SPARE):
                    continue
                bpy.ops.mesh.primitive_ico_sphere_add(
                    subdivisions=2 if size > 0.1 else 1, radius=size,
                    location=(x + ox - WIDE / 2,
                              -0.20 * lumps(x, z) - 0.05, z + oz))
                stone = bpy.context.active_object
                own = random.Random(seed)
                for vertex in stone.data.vertices:
                    vertex.co *= own.uniform(0.86, 1.10)
                stone.scale, stone.rotation_euler = shape, (0, turn % 0.9 - 0.45, 0)
                stone.data.materials.append(grey)
                base._flat_shade(stone)


def rock(rng):
    big, fine, wobble = waves(rng, 8, 1, 4), waves(rng, 8, 7, 15), waves(rng, 6, 1, 4)
    beds = 5
    jut = [rng.uniform(-1, 1) for _ in range(beds)]
    shade = [0.30, 0.78, 0.48, 0.92, 0.15]

    def bed(x, z):
        at = (z / DEEP * beds + 0.55 * wobble(x, z) * beds / 4) % beds
        return int(at) % beds, at % 1.0

    def relief(x, z, r):
        k, through = bed(x, z)
        # Each bed leans out towards its top, then steps back to the next.
        return (0.40 * big(x, z) + 0.22 * fine(x, z) + 0.16 * jut[k]
                + 0.26 * through + 0.20 * r)

    wall(rng, 26, 20, relief, 0.38,
         lambda x, z, r: shade[bed(x, z)[0]] + 0.40 * (r - 0.5), (0.25, 0.42))


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) < 2 or args[0] not in ("soil", "rock"):
        print(__doc__)
        return 2
    base.clear_scene()
    base.build_camera_and_lights(WIDE, DEEP)
    for obj in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(obj, do_unlink=True)
    sun("key", 3.3, 52.0, -42.0)
    sun("fill", 0.5, 80.0, 60.0, (0.80, 0.88, 1.0))
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.20, 0.21, 0.24, 1)
    bpy.context.scene.world = world
    base.configure_render(args[1], TILE)
    bpy.context.scene.view_settings.view_transform = "Standard"
    globals()[args[0]](random.Random(71 if args[0] == "soil" else 19))
    bpy.context.scene.render.filepath = os.path.join(args[1], "frame_00.png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED %s  %s  %.1f x %.1f m" % (args[0], TILE, WIDE, DEEP))
    return 0


if __name__ == "__main__":
    sys.exit(main())
