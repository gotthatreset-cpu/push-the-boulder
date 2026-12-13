"""Model the rest of the mountain in Blender: what stands behind the climb and
what lies in the way of it.

    blender --background --python tools/blender/make_scenery.py -- <kind> <outdir>

<kind> is one of peaks, clouds, trees, crystal, ice, mud.

The camera, lights, grey materials and crop-at-the-ground rule are
make_scatter.py's, imported rather than copied, so everything on the hillside
is lit from the same place. Every kind is eight variants except the crystal,
which is one object turned through a full revolution in sixteen frames.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_scatter as base  # noqa: E402

# tile in pixels, width of the frame in metres, number of frames
KINDS = {
    "peaks": ((512, 384), 2.4, 8),
    "clouds": ((256, 128), 2.2, 8),
    "trees": ((128, 256), 1.1, 8),
    "crystal": ((128, 128), 1.2, 16),
    "ice": ((256, 64), 2.0, 8),
    "mud": ((256, 64), 2.0, 8),
}
MATERIALS = {}


def paint(obj, name, grey, roughness=0.8):
    """Give the object a shared grey. Names are tones, not colours: the
    engine supplies every colour."""
    if name not in MATERIALS:
        MATERIALS[name] = base._material(name, grey, roughness)
    obj.data.materials.append(MATERIALS[name])
    base._flat_shade(obj)
    return obj


def displace(obj, size, strength):
    texture = bpy.data.textures.new("noise", type="CLOUDS")
    texture.noise_scale = size
    modifier = obj.modifiers.new(name="noise", type="DISPLACE")
    modifier.texture = texture
    modifier.texture_coords = "GLOBAL"  # so each position gets its own noise
    modifier.strength = strength


def cone(rng, radius, height, x, y, z, sides):
    bpy.ops.mesh.primitive_cone_add(
        vertices=sides, radius1=radius, radius2=0.0, depth=height,
        location=(x, y, z + height / 2.0),
        rotation=(0.0, 0.0, rng.uniform(0.0, math.tau)),
    )
    return bpy.context.active_object


def peaks(rng, _index):
    """One main summit with a shoulder or two. Built as a height field, so the
    ridges run down from the top the way real ones do, and snow is simply
    every face above a wandering line."""
    summits = [(rng.uniform(-0.12, 0.12), rng.uniform(1.25, 1.6), 1.0)]
    for side in (-1, 1):
        if rng.random() < 0.75:
            summits.append((side * rng.uniform(0.4, 0.62), rng.uniform(0.6, 1.0), 0.62))
    ridges, turn = rng.randint(5, 7), rng.uniform(0.0, math.tau)
    steps = 34
    verts, faces = [], []
    for j in range(steps + 1):
        for i in range(steps + 1):
            x = -1.15 + 2.3 * i / steps
            y = -1.15 + 2.3 * j / steps
            z = -0.1
            for cx, top, reach in summits:
                # Steeper front to back, so the near slope reaches the ground
                # inside the mesh instead of ending in an open edge.
                away = math.hypot(x - cx, y * 1.45)
                angle = math.atan2(y, x - cx)
                crease = 1.0 + 0.16 * math.cos(ridges * angle + turn)
                z = max(z, top * (1.0 - away / (reach * crease * 1.08)))
            if z > -0.1:
                z += rng.uniform(-0.045, 0.045)
            verts.append((x, y, z))
    for j in range(steps):
        for i in range(steps):
            a = j * (steps + 1) + i
            faces.append((a, a + 1, a + steps + 2))
            faces.append((a, a + steps + 2, a + steps + 1))
    mesh = bpy.data.meshes.new("peak")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("peak", mesh)
    bpy.context.collection.objects.link(obj)
    paint(obj, "rock", 0.30)
    paint(obj, "snow", 0.92)
    line = summits[0][1] * 0.62
    for face in mesh.polygons:
        x, _y, z = face.center
        if z > line + 0.10 * math.sin(x * 11.0 + turn):
            face.material_index = 1
    return [obj]


def clouds(rng, _index):
    """A heap of puffs melted into one skin: heaped on top, nearly flat
    underneath, and floating clear of the frame all round. They used to stand
    on its bottom edge like everything else, and looked sliced off."""
    parts = []
    count = rng.randint(8, 12)
    floor = 0.20
    for k in range(count):
        along = (k + 0.5) / count * 2.0 - 1.0
        size = (0.34 - 0.19 * abs(along) ** 1.4) * rng.uniform(0.78, 1.18)
        bpy.ops.mesh.primitive_ico_sphere_add(
            subdivisions=4, radius=size,
            location=(along * 0.74, rng.uniform(-0.16, 0.16),
                      floor + size * rng.uniform(0.30, 0.95)),
        )
        parts.append(bpy.context.active_object)
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    cloud = bpy.context.active_object
    for vertex in cloud.data.vertices:
        if vertex.co.z < floor:
            vertex.co.z = floor + (vertex.co.z - floor) * 0.22
    melt = cloud.modifiers.new(name="melt", type="REMESH")
    melt.mode, melt.voxel_size = "VOXEL", 0.022
    soften = cloud.modifiers.new(name="soften", type="SMOOTH")
    soften.factor, soften.iterations = 0.5, 7
    displace(cloud, 0.20, 0.05)
    again = cloud.modifiers.new(name="again", type="SMOOTH")
    again.factor, again.iterations = 0.5, 3
    bpy.ops.object.convert(target="MESH")
    cloud = bpy.context.active_object
    paint(cloud, "cloud", 0.95, 1.0)
    # Smooth, unlike everything else here: facets make it a boulder.
    for face in cloud.data.polygons:
        face.use_smooth = True
    return [cloud]


def trees(rng, _index):
    """A pine: a trunk and a stack of ragged skirts."""
    parts = [paint(cone(rng, 0.075, 1.5, 0.0, 0.0, -0.1, 7), "bark", 0.22)]
    tall = rng.uniform(1.55, 2.0)
    tiers = rng.randint(4, 6)
    bottom = rng.uniform(0.22, 0.34)
    for k in range(tiers):
        share = k / float(tiers)
        radius = (0.43 - 0.30 * share) * rng.uniform(0.9, 1.1)
        z = bottom + (tall - bottom) * share * 0.86
        height = (tall - bottom) / tiers * 1.75
        height = min(height, tall - z)
        skirt = cone(rng, radius, height, rng.uniform(-0.02, 0.02), 0.0, z, 9)
        skirt.rotation_euler[0] = rng.uniform(-0.06, 0.06)
        skirt.rotation_euler[1] = rng.uniform(-0.06, 0.06)
        for vertex in skirt.data.vertices:
            if vertex.co.z < 0.0:
                vertex.co.x *= rng.uniform(0.78, 1.12)
                vertex.co.y *= rng.uniform(0.78, 1.12)
                vertex.co.z -= rng.uniform(0.0, 0.05)
        parts.append(paint(skirt, "needles", 0.5))
    return parts


def gem(rng, size, x, y, z, lean):
    """A hexagonal crystal, pointed at both ends."""
    verts = [(0, 0, size * 1.9), (0, 0, -size * 1.2)]
    for level in (0.75, -0.45):
        for k in range(6):
            a = k * math.tau / 6.0
            verts.append((math.cos(a) * size * 0.62, math.sin(a) * size * 0.62,
                          level * size))
    faces = []
    for k in range(6):
        n = (k + 1) % 6
        faces += [(0, 2 + k, 2 + n), (2 + k, 8 + k, 8 + n, 2 + n), (1, 8 + n, 8 + k)]
    mesh = bpy.data.meshes.new("gem")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("gem", mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = (x, y, z)
    obj.rotation_euler = (lean[0], lean[1], rng.uniform(0.0, 1.0))
    return paint(obj, "gem", 0.72, 0.18)


def crystal(_rng, index):
    """Frame `index` of a cluster turning on the spot."""
    turn = index / 16.0 * math.tau
    rng = random.Random(5)  # the SAME cluster every frame
    parts = [gem(rng, 0.25, 0.0, 0.0, 0.42, (0.0, 0.0))]
    parts[0].rotation_euler[2] += turn
    for k in range(3):
        a = turn + k * math.tau / 3.0
        parts.append(gem(
            rng, 0.115, math.cos(a) * 0.30, math.sin(a) * 0.30, 0.25,
            (-math.sin(a) * 0.45, math.cos(a) * 0.45)))
    return parts


def ice(rng, _index):
    """Plates and low shards shoved up out of a frozen patch."""
    parts = []
    for _k in range(rng.randint(9, 14)):
        shard = cone(rng, rng.uniform(0.05, 0.13), rng.uniform(0.10, 0.36),
                     rng.uniform(-0.82, 0.82), rng.uniform(-0.2, 0.2), -0.04,
                     rng.randint(4, 5))
        shard.rotation_euler[1] = rng.uniform(-0.6, 0.6)
        parts.append(paint(shard, "ice", 0.86, 0.15))
    return parts


def mud(rng, _index):
    """Wet heaps, low and rounded."""
    parts = []
    for _k in range(rng.randint(6, 9)):
        size = rng.uniform(0.12, 0.26)
        bpy.ops.mesh.primitive_ico_sphere_add(
            subdivisions=3, radius=size,
            location=(rng.uniform(-0.68, 0.68), rng.uniform(-0.15, 0.15), 0.0))
        heap = paint(bpy.context.active_object, "mud", 0.42, 0.22)
        heap.scale = (1.0, 0.8, rng.uniform(0.35, 0.75))
        displace(heap, 0.12, 0.05)
        parts.append(heap)
    return parts


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) < 2 or args[0] not in KINDS:
        print(__doc__)
        return 2
    kind, outdir = args[0], args[1]
    tile, width, count = KINDS[kind]
    height = width * tile[1] / tile[0]

    base.clear_scene()
    base.build_camera_and_lights(max(width, height), height)
    base.configure_render(outdir, tile)
    if kind == "clouds":
        # Light comes up at a cloud from all round it. Without this its
        # underside is as black as a boulder's.
        world = bpy.data.worlds.new("air")
        world.use_nodes = True
        world.node_tree.nodes["Background"].inputs[0].default_value = (0.34, 0.38, 0.46, 1)
        bpy.context.scene.world = world
    for index in range(count):
        parts = globals()[kind](random.Random(9100 + index * 37), index)
        bpy.context.scene.render.filepath = os.path.join(
            outdir, "frame_%02d.png" % index)
        bpy.ops.render.render(write_still=True)
        base._delete(parts)
    print("RENDERED %d %s  tile=%s  metres=%.3fx%.3f"
          % (count, kind, tile, width, height))
    return 0


if __name__ == "__main__":
    sys.exit(main())
