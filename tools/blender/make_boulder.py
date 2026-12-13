"""Model the boulder in Blender and render it as a rolling sprite sheet.

Run it as:

    blender --background --python tools/blender/make_boulder.py -- <outdir>

Why a sheet of frames instead of one sprite rotated in the engine:

A 2D sprite rotation turns the SHADING with the rock, so the lit side swings
around as it rolls and it reads as a spinning picture rather than a rolling
stone. Rendering each frame with the rock turned and the light left where it
is keeps the highlight on top, which is the whole point.

The rock is rendered neutral grey. BoulderCatalog already gives every boulder
type a body colour, and the engine multiplies it in, so one sheet serves
granite, basalt and the rest.

Cycles on the CPU, not EEVEE: this runs headless on machines with no GPU
context, and EEVEE needs one.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip
from mathutils import Vector, noise  # type: ignore

FRAMES = 32          # one full roll; 32 is smooth at the speeds the rock moves
TILE = 256           # pixels per frame
COLUMNS = 8          # sheet is 8 x 4 = 2048 x 1024, safe on mobile GPUs
SAMPLES = 96
SEED = 7


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def build_rock() -> "bpy.types.Object":
    """An icosphere beaten up by two scales of noise.

    One scale alone looks like a golf ball or like melted wax; a coarse
    displacement for the overall lumpiness plus a fine one for surface grain
    is what makes it read as stone.
    """
    # Subdivision 4, not 5. The game is flat-shaded low-poly everywhere else,
    # and a smooth high-poly rock rendered into it looks like a photograph
    # pasted onto a vector drawing. Bigger triangles give planes that catch
    # the light the way the hill's facets do.
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=1.0)
    rock = bpy.context.active_object
    rock.name = "Boulder"
    # Round, with just enough wobble to be stone and not a ball bearing. It was
    # squashed and beaten up far harder, to make the turning readable from its
    # outline - and looked like a potato. The markings in the material do that
    # job now, so the outline does not have to.
    for name, size, strength in (("coarse", 0.95, 0.10), ("fine", 0.13, 0.05)):
        texture = bpy.data.textures.new(f"rock_{name}", type="CLOUDS")
        texture.noise_scale = size
        texture.noise_depth = 4
        modifier = rock.modifiers.new(name=f"disp_{name}", type="DISPLACE")
        modifier.texture = texture
        modifier.strength = strength
        modifier.mid_level = 0.5

    # Flat-ish facets rather than a smooth blob: stone has planes on it.
    bevel = rock.modifiers.new(name="bevel", type="BEVEL")
    bevel.width = 0.012
    bevel.segments = 2

    # Flat shading, deliberately. Smooth normals average the facets away and
    # give back the potato this is trying not to be.
    for polygon in rock.data.polygons:
        polygon.use_smooth = False

    material = bpy.data.materials.new("rock")
    material.use_nodes = True
    principled = material.node_tree.nodes["Principled BSDF"]
    principled.inputs["Base Color"].default_value = (0.52, 0.51, 0.49, 1.0)
    principled.inputs["Roughness"].default_value = 0.86
    _set_if_present(principled, "Specular IOR Level", 0.22)
    _set_if_present(principled, "Metallic", 0.0)
    _add_markings(rock, material, principled)
    rock.data.materials.append(material)
    return rock


def _add_markings(rock, material, principled) -> None:
    """Darker and paler patches fixed to the stone, so a round one is still
    seen to roll. One shade per facet: a soft texture over facets looked like
    clouds on a moon."""
    mesh = rock.data
    shades = mesh.color_attributes.new("shade", "FLOAT_COLOR", "CORNER")
    rng = random.Random(SEED)
    for polygon in mesh.polygons:
        patch = noise.noise(polygon.center * 2.1 + Vector((3.1, 1.7, 5.3)))
        value = 0.50 + (-0.17 if patch < -0.16 else 0.07 if patch > 0.22 else 0.0)
        value += rng.uniform(-0.035, 0.035)
        for loop in polygon.loop_indices:
            shades.data[loop].color = (value, value * 0.98, value * 0.945, 1.0)
    attribute = material.node_tree.nodes.new("ShaderNodeVertexColor")
    attribute.layer_name = "shade"
    material.node_tree.links.new(
        attribute.outputs["Color"], principled.inputs["Base Color"])


def _set_if_present(node, socket_name: str, value) -> None:
    """Principled BSDF socket names move between Blender versions."""
    if socket_name in node.inputs:
        node.inputs[socket_name].default_value = value


def build_camera_and_lights() -> None:
    # Orthographic, looking straight down -Y, so the render is a flat
    # side-on view that drops into a 2D scene without perspective skew.
    camera_data = bpy.data.cameras.new("cam")
    camera_data.type = "ORTHO"
    # A little over the rock's 1.0 radius, so the bevel and the noise peaks
    # are not clipped at the frame edge.
    camera_data.ortho_scale = 2.32
    camera = bpy.data.objects.new("cam", camera_data)
    camera.location = (0.0, -6.0, 0.0)
    camera.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    bpy.context.collection.objects.link(camera)
    bpy.context.scene.camera = camera

    # Key light from upper left, matching the game's sky: the hill is lit
    # from that side and a rock lit from elsewhere looks pasted on.
    key_data = bpy.data.lights.new("key", type="AREA")
    key_data.energy = 900.0
    key_data.size = 6.0
    key = bpy.data.objects.new("key", key_data)
    key.location = (-4.0, -4.5, 4.5)
    key.rotation_euler = (math.radians(52.0), 0.0, math.radians(-42.0))
    bpy.context.collection.objects.link(key)

    # Cool fill from the right so the shadow side is not dead black; the sky
    # in this game is bright blue and would bounce.
    fill_data = bpy.data.lights.new("fill", type="AREA")
    fill_data.energy = 160.0
    fill_data.size = 8.0
    fill_data.color = (0.62, 0.74, 0.95)
    fill = bpy.data.objects.new("fill", fill_data)
    fill.location = (4.5, -3.0, -1.5)
    fill.rotation_euler = (math.radians(100.0), 0.0, math.radians(58.0))
    bpy.context.collection.objects.link(fill)


def configure_render(outdir: str) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = SAMPLES
    scene.cycles.use_denoising = True
    scene.render.resolution_x = TILE
    scene.render.resolution_y = TILE
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    # Transparent film: the sheet has to composite over the sky and the hill.
    scene.render.film_transparent = True
    scene.cycles.seed = SEED
    os.makedirs(outdir, exist_ok=True)


def render_frames(rock, outdir: str, frames: int) -> list:
    paths = []
    for index in range(frames):
        # Rotate about the view axis (Y, since the camera looks down -Y).
        # Positive: Blender's +Y rotation carries the top (+Z) towards +X,
        # which from this camera is up-to-right, a CLOCKWISE roll - the way
        # a rock turns going up a hill that climbs to the right. This was
        # negative, with a comment saying the same thing, and the boulder
        # rolled backwards. tools/validate.gd measures it.
        # Always a fraction of a FULL turn, even on a short smoke run, so a
        # 2-frame test still shows two genuinely different sides.
        rock.rotation_euler = (0.0, index * (2.0 * math.pi / FRAMES), 0.0)
        path = os.path.join(outdir, f"frame_{index:02d}.png")
        bpy.context.scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        paths.append(path)
        print(f"  frame {index + 1}/{FRAMES}", flush=True)
    return paths


def main() -> int:
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    outdir = args[0] if args else "boulder_frames"
    # Second argument trims the run for a smoke test of the Blender API,
    # which is version-sensitive and not worth 32 renders to discover.
    frames = int(args[1]) if len(args) > 1 else FRAMES

    clear_scene()
    rock = build_rock()
    build_camera_and_lights()
    configure_render(outdir)
    paths = render_frames(rock, outdir, frames)

    print("RENDERED %d frames into %s" % (len(paths), outdir))
    print("TILE=%d COLUMNS=%d FRAMES=%d" % (TILE, COLUMNS, FRAMES))
    return 0


if __name__ == "__main__":
    sys.exit(main())
