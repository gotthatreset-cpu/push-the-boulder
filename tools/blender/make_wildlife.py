"""Render the animals on the hillside from Quaternius's animated models.

    blender --background --disable-autoexec \\
        --python tools/blender/make_wildlife.py -- <land|birds> <models> <outdir>

<models> is a folder holding Deer.glb Stag.glb Fox.glb Wolf.glb Alpaca.glb
and eagle.fbx. They are CC0; assets/sprites/CREDITS.md says where
from. They are not in the repository: the sheets are what the game needs.

    land    24 tiles an animal, 192 px, three rows of eight:
              0-3  standing, then the head going down     (Eating)
              4-7  grazing or sniffing, to play there and back
              8-15 Walk    16-23 Gallop
    birds   8 tiles a bird, one wing beat.

Everything faces up-hill (right); the engine flips it. In colour, and lit like
make_props.py. The metres each tile covers must match wildlife.gd.
"""

import math
import os
import sys

import bpy  # type: ignore  # provided by Blender, not pip

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_scatter as base  # noqa: E402

TILE = (192, 192)
FRAMES = 8

# file, metres per model unit, metres per tile, turn to face right,
# frames of "Eating" for the head going down, and for grazing
LAND = (
    ("Deer.glb", 0.365, 2.8, (0, 5, 10, 15), (30, 36, 42, 48)),
    ("Stag.glb", 0.385, 3.0, (0, 6, 12, 18), (60, 66, 72, 78)),
    ("Fox.glb", 0.250, 1.75, (0, 3, 5, 7), (9, 13, 17, 21)),
    ("Wolf.glb", 0.375, 2.6, (0, 3, 5, 7), (9, 13, 17, 21)),
    ("Alpaca.glb", 0.375, 3.3, (0, 5, 10, 15), (34, 41, 48, 55)),
)
# file, clip, scale, metres per tile, heading, roll towards us, colours
BIRDS = (
    ("eagle.fbx", "Flying", 0.18, 2.5, -68, 24,
     {"Wings": "5a4330", "Head": "ece6d8", "Beak": "e0a52e", "Claws": "e0a52e"}),
    # The same bird again, as a raven: the pack's small one hardly flaps.
    ("eagle.fbx", "Flying", 0.085, 1.2, -62, 30, {"": "2f333d"}),
)


def load(path):
    if path.endswith(".glb"):
        bpy.ops.import_scene.gltf(filepath=path)
    else:
        bpy.ops.import_scene.fbx(filepath=path)
    for obj in list(bpy.data.objects):
        # The glTF importer's bone-shape helper, and the artist's own lights.
        if obj.name.startswith("Icosphere") or obj.type in ("CAMERA", "LIGHT"):
            bpy.data.objects.remove(obj, do_unlink=True)
    armature = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    root = armature
    while root.parent:
        root = root.parent
    pivot = bpy.data.objects.new("pivot", None)
    bpy.context.collection.objects.link(pivot)
    root.parent = pivot
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            base._flat_shade(obj)
    return armature, pivot


def pose(armature, clip, frame):
    action = next(a for a in bpy.data.actions if a.name.split("|")[-1] == clip)
    data = armature.animation_data or armature.animation_data_create()
    for track in list(data.nla_tracks):
        data.nla_tracks.remove(track)
    data.action = action
    if getattr(data, "action_slot", None) is None and action.slots:
        data.action_slot = action.slots[0]
    bpy.context.scene.frame_set(int(frame), subframe=frame - int(frame))
    return action


def span(clip):
    action = next(a for a in bpy.data.actions if a.name.split("|")[-1] == clip)
    return action.frame_range


def matte():
    for material in bpy.data.materials:
        node = material.node_tree and material.node_tree.nodes.get("Principled BSDF")
        if node:
            base._set_if_present(node, "Roughness", 0.9)
            base._set_if_present(node, "Metallic", 0.0)
            base._set_if_present(node, "Specular IOR Level", 0.15)
            base._set_if_present(node, "Emission Strength", 0.0)


def stage(outdir, metres, centred):
    base.build_camera_and_lights(metres, 0.0 if centred else metres)
    base.configure_render(outdir, TILE)
    # Coloured, so the light as it is and not a film curve.
    bpy.context.scene.view_settings.view_transform = "Standard"


def shoot(outdir, index):
    bpy.context.scene.render.filepath = os.path.join(outdir, "frame_%03d.png" % index)
    bpy.ops.render.render(write_still=True)


def land(models, outdir):
    index = 0
    for name, scale, metres, lower, graze in LAND:
        base.clear_scene()
        armature, pivot = load(os.path.join(models, name))
        pivot.scale = (scale,) * 3
        pivot.rotation_euler = (0.0, 0.0, math.radians(90.0))
        # Heads reach further forward than tails do back.
        pivot.location.x = -metres * (0.11 if name.startswith("Alpaca") else 0.06)
        matte()
        stage(outdir, metres, False)
        frames = [("Eating", f) for f in lower + graze]
        for clip in ("Walk", "Gallop"):
            start, end = span(clip)
            frames += [(clip, start + (end - start) * k / FRAMES)
                       for k in range(FRAMES)]
        for clip, frame in frames:
            pose(armature, clip, frame)
            shoot(outdir, index)
            index += 1
        print("ANIMAL %s  %.2f m a tile" % (name, metres))


def birds(models, outdir):
    index = 0
    for name, clip, scale, metres, heading, roll, colours in BIRDS:
        base.clear_scene()
        armature, pivot = load(os.path.join(models, name))
        pivot.scale = (scale,) * 3
        pivot.rotation_mode = "ZYX"
        # Turned a little off side-on and tipped, or the wings are edge-on
        # for half the beat and there is nothing there.
        pivot.rotation_euler = (math.radians(roll), 0.0, math.radians(heading))
        for material in bpy.data.materials:
            node = material.node_tree and material.node_tree.nodes.get("Principled BSDF")
            colour = colours.get(material.name, colours.get(""))
            if node and colour:
                rgb = [(int(colour[i:i + 2], 16) / 255.0) ** 2.2 for i in (0, 2, 4)]
                node.inputs["Base Color"].default_value = (*rgb, 1.0)
        matte()
        stage(outdir, metres, True)
        start, end = span(clip)
        for k in range(FRAMES):
            pose(armature, clip, start + (end - start) * k / FRAMES)
            shoot(outdir, index)
            index += 1
        print("BIRD %s  %.2f m a tile" % (name, metres))


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) < 3 or args[0] not in ("land", "birds"):
        print(__doc__)
        return 2
    (land if args[0] == "land" else birds)(args[1], args[2])
    return 0


if __name__ == "__main__":
    sys.exit(main())
