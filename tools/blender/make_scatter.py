"""Model the hillside scatter in Blender: plants and loose rocks.

Run it as:

    blender --background --python tools/blender/make_scatter.py -- <kind> <outdir> [variants]

where <kind> is "plants" or "rocks".

Two kinds, one script, because everything except the mesh is shared: the same
orthographic side-on camera, the same two lights aimed to match the hill's
lighting, the same neutral-grey material, the same transparent film. Splitting
them would have meant keeping two copies of that in step.

WHY VARIANTS AND NOT ROTATION FRAMES
make_boulder.py renders one object turned through a full roll, because the
boulder rolls. Nothing here rolls: a plant and a half-buried rock sit still.
What they need instead is to not all be the same plant. So each tile is a
DIFFERENT object grown from its own seed, and the engine picks one per scatter
position. Eight is enough that a screenful does not visibly repeat.

WHY THE BOTTOM IS CROPPED, NOT MODELLED
Both kinds sit on the ground, so the sprite has to meet the surface with no
gap and no overhang. Rather than cut a flat base into the mesh - boolean
surgery that breaks differently in every Blender version - the camera frame
simply STARTS at z = 0. Everything below the ground plane is outside the
frame and never rendered. The sprite's bottom edge is therefore exactly the
ground plane, which is the one thing the engine needs to know to place it.

Rendered neutral grey and tinted by the engine, like the boulder: the hill's
palette changes with every zone, and eight zones of pre-coloured plants would
be sixteen sheets instead of two.

Cycles on the CPU, not EEVEE: this runs headless on machines with no GPU
context, and EEVEE needs one.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip

SAMPLES = 64          # less than the boulder's 96: these are small on screen
VARIANTS = 8
COLUMNS = 4

# tile pixels, ortho width in metres, frame height in metres.
# Rocks are wider than tall because a rock sitting on the ground is; plants
# are square because a tuft is about as wide as it is high once it fans out.
KINDS = {
    "plants": {"tile": (128, 128), "ortho": 1.00, "height": 1.00},
    "rocks": {"tile": (256, 128), "ortho": 1.90, "height": 0.95},
}


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _set_if_present(node, socket_name: str, value) -> None:
    """Principled BSDF socket names move between Blender versions."""
    if socket_name in node.inputs:
        node.inputs[socket_name].default_value = value


def _material(name: str, grey: float, roughness: float) -> "bpy.types.Material":
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    principled = material.node_tree.nodes["Principled BSDF"]
    principled.inputs["Base Color"].default_value = (grey, grey, grey, 1.0)
    principled.inputs["Roughness"].default_value = roughness
    _set_if_present(principled, "Specular IOR Level", 0.2)
    _set_if_present(principled, "Metallic", 0.0)
    return material


def _flat_shade(obj) -> None:
    """Flat shading, deliberately: the whole game is faceted low-poly, and a
    smoothly shaded blob rendered into it looks like a photograph pasted onto
    a vector drawing."""
    for polygon in obj.data.polygons:
        polygon.use_smooth = False


def _pivot_at_world_origin(obj) -> None:
    """Move the object's origin to (0, 0, 0) so later rotation pivots at the
    GROUND rather than at the object's middle - a blade tilted about its
    middle lifts its base out of the soil."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.context.scene.cursor.location = (0.0, 0.0, 0.0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")


# --------------------------------------------------------------------------
# plants
# --------------------------------------------------------------------------

BUSH_FROM = 5  # variants 0-4 are grass, 5-7 are scrub


def build_plant(rng: random.Random, index: int, material) -> list:
    """A tuft of blades, or a low scrub bush.

    The split is by INDEX, not by a dice roll. Rolling for it gave seven
    grass tufts and one bush out of eight, because that is what an unweighted
    coin does to a sample of eight, and a screenful of nothing but grass fans
    reads as a texture rather than as plants. Fixing the mix is the point of
    having variants at all.
    """
    if index >= BUSH_FROM:
        return _build_bush(rng, material)
    return _build_blades(rng, material)


def _build_blades(
    rng: random.Random, material, count: int = 0,
    low: float = 0.46, high: float = 0.80, spread: float = 0.55,
) -> list:
    blades = []
    count = count or rng.randint(5, 9)
    for index in range(count):
        height = rng.uniform(low, high)
        # Tapered, not a cylinder: a blade of grass narrows to a point, and
        # the taper is what reads at a few pixels wide.
        bpy.ops.mesh.primitive_cone_add(
            vertices=5,
            radius1=rng.uniform(0.028, 0.045),
            radius2=0.0,
            depth=height,
            location=(0.0, 0.0, height / 2.0),
        )
        blade = bpy.context.active_object
        blade.name = "blade_%d" % index
        _pivot_at_world_origin(blade)
        # Fan outward EVENLY around the clump. Blender applies an XYZ euler
        # in that order, so the Y lean tips the blade towards +X and the Z
        # rotation then carries that lean round to the blade's own bearing.
        # Spacing the bearings instead of drawing them at random is what
        # keeps a 5-blade tuft from coming out as a one-sided mohican.
        lean = rng.uniform(0.15, spread)
        azimuth = (index / float(count)) * math.tau + rng.uniform(-0.3, 0.3)
        blade.rotation_euler = (rng.uniform(-0.12, 0.12), lean, azimuth)
        # Base jitter scales with the splay, so a wide scrub spreads its
        # roots and a narrow tuft keeps them together. Worst-case reach is
        # height * sin(spread) + jitter: grass 0.80 * 0.52 + 0.05 = 0.47,
        # scrub 0.38 * 0.89 + 0.10 = 0.44. Both inside the frame's 0.5
        # half-width, which is why nothing on the sheet is clipped.
        blade.location = (
            rng.uniform(-spread * 0.09, spread * 0.09),
            rng.uniform(-0.05, 0.05),
            0.0,
        )
        _flat_shade(blade)
        blade.data.materials.append(material)
        blades.append(blade)
    return blades


def _build_bush(rng: random.Random, material) -> list:
    """Low scrub: a dense mound of short, splayed twigs.

    Two earlier attempts built this from displaced icosphere lumps, and both
    read as a mossy boulder rather than a bush - the second one even with
    blades pushed through it. The reason is structural, not a matter of
    tuning: a faceted low-poly mound IS the silhouette of a stone, and the
    rock sheet is rendered from the very same recipe one function below. No
    amount of extra noise was going to separate them.

    So the scrub has no solid mass at all. It is thirty-odd short blades
    splayed almost flat, which gives a ragged, see-through outline that a
    rock cannot accidentally produce. It also costs less to build than the
    lumps did.
    """
    return _build_blades(
        rng, material, count=rng.randint(22, 34),
        low=0.20, high=0.38, spread=1.10,
    )


# --------------------------------------------------------------------------
# rocks
# --------------------------------------------------------------------------

def build_rock(rng: random.Random, material) -> list:
    """A lump of stone, same two-scale noise recipe as the boulder.

    Centred on z = 0 so the camera crops it at the ground line, which makes
    it read as half-buried rather than balanced on the surface. Loose rock on
    a hillside is bedded in, and a rock drawn sitting on top of the line
    looks like it is about to roll.
    """
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1.0)
    rock = bpy.context.active_object
    rock.name = "rock"
    rock.rotation_euler = (0.0, rng.uniform(-0.35, 0.35), rng.uniform(0.0, math.tau))

    for name, size, strength in (("coarse", 0.45, 0.42), ("fine", 0.12, 0.05)):
        texture = bpy.data.textures.new("stone_%s" % name, type="CLOUDS")
        texture.noise_scale = size
        texture.noise_depth = 4
        modifier = rock.modifiers.new(name="disp_%s" % name, type="DISPLACE")
        modifier.texture = texture
        modifier.strength = strength
        modifier.mid_level = 0.5

    # Scaled LAST, and deliberately: object scale is applied after the
    # modifier stack, so the displacement is sculpted at radius 1 - where
    # the noise scale is tuned - and the whole lumpy result is then shrunk
    # to fit the frame. Scaling first would have shrunk the rock into the
    # noise and given back a smooth egg.
    #
    # The displaced mesh reaches about 1.21 from centre (radius 1 plus half
    # the 0.42 coarse strength). The frame is 0.95 either side of centre, so
    # x stays under 0.76 to leave a margin, and z is squashed well below
    # that because an outcrop is wider than it is tall.
    rock.scale = (rng.uniform(0.62, 0.76), 0.60, rng.uniform(0.42, 0.60))

    _flat_shade(rock)
    rock.data.materials.append(material)
    return [rock]


# --------------------------------------------------------------------------
# scene
# --------------------------------------------------------------------------

def build_camera_and_lights(ortho: float, frame_height: float) -> None:
    camera_data = bpy.data.cameras.new("cam")
    camera_data.type = "ORTHO"
    # ortho_scale is the LONGER frame axis in Blender, and both kinds here
    # are at least as wide as they are tall, so this is the width.
    camera_data.ortho_scale = ortho
    camera = bpy.data.objects.new("cam", camera_data)
    # Raised by half the frame height so the frame's bottom edge lands on
    # z = 0. This is what crops the buried half; see the module docstring.
    camera.location = (0.0, -6.0, frame_height / 2.0)
    camera.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    bpy.context.collection.objects.link(camera)
    bpy.context.scene.camera = camera

    # Key from upper left and a cool fill from the right, the same aim as the
    # boulder's. The scatter and the boulder share a hillside; lighting them
    # from different directions is the fastest way to make both look wrong.
    key_data = bpy.data.lights.new("key", type="AREA")
    key_data.energy = 220.0
    key_data.size = 3.0
    key = bpy.data.objects.new("key", key_data)
    key.location = (-2.2, -2.6, 2.6)
    key.rotation_euler = (math.radians(52.0), 0.0, math.radians(-42.0))
    bpy.context.collection.objects.link(key)

    fill_data = bpy.data.lights.new("fill", type="AREA")
    fill_data.energy = 55.0
    fill_data.size = 4.0
    fill_data.color = (0.62, 0.74, 0.95)
    fill = bpy.data.objects.new("fill", fill_data)
    fill.location = (2.4, -2.0, 0.6)
    fill.rotation_euler = (math.radians(100.0), 0.0, math.radians(58.0))
    bpy.context.collection.objects.link(fill)


def configure_render(outdir: str, tile: tuple) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = SAMPLES
    scene.cycles.use_denoising = True
    scene.render.resolution_x = tile[0]
    scene.render.resolution_y = tile[1]
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    # Transparent film: the sheet has to composite over the hill.
    scene.render.film_transparent = True
    os.makedirs(outdir, exist_ok=True)


def _delete(objects) -> None:
    for obj in objects:
        bpy.data.objects.remove(obj, do_unlink=True)


def render_variants(kind: str, outdir: str, variants: int) -> list:
    plants = kind == "plants"
    if plants:
        material = _material("plant", 0.60, 0.78)
    else:
        material = _material("stone", 0.52, 0.86)

    paths = []
    for index in range(variants):
        # Seeded per variant, so variant 3 is the same plant on every machine
        # and on every re-render. Without this a re-render to fix the
        # lighting would silently reshuffle every plant in the game.
        rng = random.Random(4000 + index * 101)
        bpy.context.scene.cycles.seed = 11 + index
        parts = (build_plant(rng, index, material) if plants
                 else build_rock(rng, material))
        path = os.path.join(outdir, "frame_%02d.png" % index)
        bpy.context.scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        _delete(parts)
        paths.append(path)
        print("  %s variant %d/%d" % (kind, index + 1, variants), flush=True)
    return paths


def main() -> int:
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    if not args or args[0] not in KINDS:
        print(__doc__)
        return 2
    kind = args[0]
    outdir = args[1] if len(args) > 1 else "%s_frames" % kind
    # Third argument trims the run for a smoke test of the Blender API,
    # which is version-sensitive and not worth 8 renders to discover.
    variants = int(args[2]) if len(args) > 2 else VARIANTS

    spec = KINDS[kind]
    clear_scene()
    build_camera_and_lights(spec["ortho"], spec["height"])
    configure_render(outdir, spec["tile"])
    paths = render_variants(kind, outdir, variants)

    print("RENDERED %d %s variants into %s" % (len(paths), kind, outdir))
    print("TILE=%dx%d COLUMNS=%d ORTHO=%.2f HEIGHT=%.2f" % (
        spec["tile"][0], spec["tile"][1], COLUMNS, spec["ortho"], spec["height"],
    ))
    return 0


if __name__ == "__main__":
    sys.exit(main())
