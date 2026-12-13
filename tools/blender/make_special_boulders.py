"""Model the four boulders that are not Granite, each in what it is made of.

    blender --background --python tools/blender/make_special_boulders.py -- <kind> <outdir> [frame ...]

<kind> is marble, gold, crystal or meteorite. Pack each with

    python tools/blender/pack_sheet.py <outdir> assets/sprites/boulder_<kind>.png 8

Same camera, same 32 frames, same clockwise roll as make_boulder.py, so the
four sheets can be swapped for Granite's frame for frame. UNLIKE Granite's,
they are IN COLOUR and the game does not tint them: gold tinted from grey was
only ever a yellow rock.
"""

import math
import os
import random
import sys

import bmesh  # type: ignore  # provided by Blender, not pip
import bpy  # type: ignore
from mathutils import Vector, noise  # type: ignore

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_boulder as base  # noqa: E402


def linear(colour):
    return [(int(colour[i:i + 2], 16) / 255.0) ** 2.2 for i in (0, 2, 4)] + [1.0]


def stone(detail, lumps, grain, seed=7):
    """An icosphere pushed in and out by two sizes of noise, kept round: the
    outline has to stay near the circle the game rolls."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=1.0)
    rock = bpy.context.active_object
    offset = Vector((seed * 1.7, seed * 0.9, seed * 2.3))
    for vertex in rock.data.vertices:
        way = vertex.co.normalized()
        push = noise.noise(way * 1.3 + offset) * lumps \
            + noise.noise(way * 5.0 + offset) * grain
        vertex.co = way * (0.985 + push)
    for polygon in rock.data.polygons:
        polygon.use_smooth = False
    return rock


def cut(corners, jitter, seed):
    """Flat faces of every size, the way something hard breaks: the hull of
    points spread unevenly over a ball. An icosphere's even triangles, with
    their edges picked out, were a disco ball."""
    rng = random.Random(seed)
    shell = bmesh.new()
    for k in range(corners):
        z = 1.0 - (2.0 * k + 1.0) / corners
        turn = k * math.pi * (3.0 - math.sqrt(5.0))
        flat = math.sqrt(1.0 - z * z)
        way = Vector((math.cos(turn) * flat, math.sin(turn) * flat, z))
        way += Vector([rng.uniform(-jitter, jitter) for _ in range(3)])
        shell.verts.new(way.normalized() * rng.uniform(1.0, 1.045))
    bmesh.ops.convex_hull(shell, input=shell.verts)
    # Faces that nearly agree become one, so some have four or five sides.
    bmesh.ops.dissolve_limit(
        shell, angle_limit=math.radians(9.0), verts=shell.verts, edges=shell.edges)
    mesh = bpy.data.meshes.new("cut")
    shell.to_mesh(mesh)
    shell.free()
    rock = bpy.data.objects.new("cut", mesh)
    bpy.context.collection.objects.link(rock)
    return rock


def material(rock, **wanted):
    made = bpy.data.materials.new("made_of")
    made.use_nodes = True
    node = made.node_tree.nodes["Principled BSDF"]
    for name, value in wanted.items():
        base._set_if_present(node, name.replace("_", " "), value)
    rock.data.materials.append(made)
    return made, node


def facets(rock, made, node, shade, socket="Base Color", name="shade"):
    """One colour to a facet, from shade(polygon)."""
    layer = rock.data.color_attributes.new(name, "FLOAT_COLOR", "CORNER")
    for polygon in rock.data.polygons:
        colour = shade(polygon)
        for loop in polygon.loop_indices:
            layer.data[loop].color = colour
    attribute = made.node_tree.nodes.new("ShaderNodeVertexColor")
    attribute.layer_name = name
    made.node_tree.links.new(attribute.outputs["Color"], node.inputs[socket])


def mixed(a, b, t):
    a, b = linear(a), linear(b)
    return [x + (y - x) * t for x, y in zip(a, b)]


def ramp(tree, source, stops):
    node = tree.nodes.new("ShaderNodeValToRGB")
    node.color_ramp.elements[0].position, node.color_ramp.elements[0].color = stops[0]
    node.color_ramp.elements[1].position, node.color_ramp.elements[1].color = stops[-1]
    for at, colour in stops[1:-1]:
        element = node.color_ramp.elements.new(at)
        element.color = colour
    tree.links.new(source, node.inputs["Fac"])
    return node.outputs["Color"]


def from_object(tree):
    """Where on the stone this is, so that a pattern turns with it."""
    return tree.nodes.new("ShaderNodeTexCoord").outputs["Object"]


def marble():
    """White, with long grey veins that wander, and a polish on it."""
    rock = stone(4, 0.05, 0.015)
    made, node = material(rock, Roughness=0.22, Specular_IOR_Level=0.5)
    tree = made.node_tree
    where = from_object(tree)
    colour = None
    for scale, width, dark, seed in ((0.95, 0.034, "7b8190", 2.0), (1.9, 0.020, "b3b3bd", 9.0)):
        field = tree.nodes.new("ShaderNodeTexNoise")
        field.noise_dimensions = "4D"
        field.inputs["W"].default_value = seed
        field.inputs["Scale"].default_value = scale
        field.inputs["Detail"].default_value = 2.5
        field.inputs["Distortion"].default_value = 0.7
        tree.links.new(where, field.inputs["Vector"])
        # A vein is where the noise passes through its middle value.
        vein = ramp(tree, field.outputs["Fac"], [
            (0.5 - width, (1, 1, 1, 1)), (0.5 - width * 0.15, linear(dark)),
            (0.5 + width * 0.15, linear(dark)), (0.5 + width, (1, 1, 1, 1))])
        if colour is None:
            colour = vein
        else:
            mix = tree.nodes.new("ShaderNodeMixRGB")
            mix.blend_type = "MULTIPLY"
            mix.inputs["Fac"].default_value = 1.0
            tree.links.new(colour, mix.inputs["Color1"])
            tree.links.new(vein, mix.inputs["Color2"])
            colour = mix.outputs["Color"]
    rng = random.Random(3)
    layer = rock.data.color_attributes.new("shade", "FLOAT_COLOR", "CORNER")
    for polygon in rock.data.polygons:
        tone = mixed("ece7dd", "ffffff", rng.random())
        for loop in polygon.loop_indices:
            layer.data[loop].color = tone
    attribute = tree.nodes.new("ShaderNodeVertexColor")
    attribute.layer_name = "shade"
    last = tree.nodes.new("ShaderNodeMixRGB")
    last.blend_type = "MULTIPLY"
    last.inputs["Fac"].default_value = 1.0
    tree.links.new(colour, last.inputs["Color1"])
    tree.links.new(attribute.outputs["Color"], last.inputs["Color2"])
    tree.links.new(last.outputs["Color"], node.inputs["Base Color"])
    return rock


def gold():
    """A nugget: metal, with facets big enough to flash as they go round."""
    rock = cut(150, 0.07, 9)
    made, node = material(rock, Roughness=0.30, Metallic=0.80)
    # What a nugget hides in its shadows is more gold, not black.
    base._set_if_present(node, "Emission Color", linear("c27a0c"))
    base._set_if_present(node, "Emission Strength", 0.16)
    rng = random.Random(11)

    def shade(polygon):
        patch = noise.noise(polygon.center * 1.8 + Vector((4.1, 2.2, 7.7)))
        return mixed("f0a41c", "ffdf74", min(max(0.5 + patch * 1.2 + rng.uniform(-0.2, 0.2), 0), 1))
    facets(rock, made, node, shade)
    return rock


def crystal():
    """Cut like a gem: big flat faces, bright edges, and light inside."""
    rock = cut(64, 0.17, 4)
    made, node = material(rock, Roughness=0.06, Specular_IOR_Level=0.9)
    rng = random.Random(5)
    tones = {}

    def shade(polygon):
        tones[polygon.index] = rng.random()
        return mixed("2f8fb5", "c9f6ff", tones[polygon.index] ** 1.3)
    facets(rock, made, node, shade)
    facets(rock, made, node,
           lambda polygon: mixed("0e4a66", "63d6f2", tones[polygon.index]),
           "Emission Color", "inner")
    base._set_if_present(node, "Emission Strength", 0.42)
    # The edges catch the light, as cut edges do.
    frame = rock.copy()
    frame.data = rock.data.copy()
    frame.data.materials.clear()
    bpy.context.collection.objects.link(frame)
    wire = frame.modifiers.new("edges", "WIREFRAME")
    wire.thickness = 0.018
    wire.offset = 0.2
    _, node = material(frame, Base_Color=linear("eafcff"), Roughness=0.3)
    base._set_if_present(node, "Emission Color", linear("c4f5ff"))
    base._set_if_present(node, "Emission Strength", 0.55)
    frame.parent = rock
    return rock


def meteorite():
    """Burnt iron, punched with holes, and still hot down in the cracks."""
    rock = stone(5, 0.04, 0.025, seed=5)
    rng = random.Random(21)
    pits = []
    while len(pits) < 15:
        way = Vector([rng.gauss(0, 1) for _ in range(3)]).normalized()
        if all(way.angle(other) > 0.42 for other, _ in pits):
            pits.append((way, rng.uniform(0.16, 0.34)))
    sunk = {}
    for vertex in rock.data.vertices:
        way = vertex.co.normalized()
        for centre, wide in pits:
            off = way.angle(centre) / wide
            if off < 1.0:
                vertex.co -= way * (1.0 - off * off) * wide * 0.27
                sunk[vertex.index] = 1.0 - off
            elif off < 1.3:
                vertex.co += way * (1.3 - off) * wide * 0.10  # the lip thrown up
    made, node = material(rock, Roughness=0.62, Metallic=0.35)

    def shade(polygon):
        patch = noise.noise(polygon.center * 3.1 + Vector((1.1, 6.2, 3.7)))
        deep = sum(sunk.get(v, 0.0) for v in polygon.vertices) / len(polygon.vertices)
        return mixed("3b3230", "85726a", min(max(0.45 + patch + rng.uniform(-0.1, 0.1)
                                                 - deep * 0.5, 0), 1))
    facets(rock, made, node, shade)
    tree = made.node_tree
    cells = tree.nodes.new("ShaderNodeTexVoronoi")
    cells.feature = "DISTANCE_TO_EDGE"
    cells.inputs["Scale"].default_value = 1.55
    wander = tree.nodes.new("ShaderNodeTexNoise")
    wander.inputs["Scale"].default_value = 3.0
    tree.links.new(from_object(tree), wander.inputs["Vector"])
    bent = tree.nodes.new("ShaderNodeVectorMath")
    bent.operation = "MULTIPLY_ADD"
    tree.links.new(wander.outputs["Color"], bent.inputs[0])
    bent.inputs[1].default_value = (0.45, 0.45, 0.45)
    tree.links.new(from_object(tree), bent.inputs[2])
    tree.links.new(bent.outputs["Vector"], cells.inputs["Vector"])
    heat = ramp(tree, cells.outputs["Distance"], [
        (0.0, linear("ffd27a")), (0.018, linear("ff7a1e")), (0.045, linear("8c2408")),
        (0.085, (0, 0, 0, 1))])
    tree.links.new(heat, node.inputs["Emission Color"])
    base._set_if_present(node, "Emission Strength", 1.7)
    return rock


KINDS = {"marble": marble, "gold": gold, "crystal": crystal, "meteorite": meteorite}


def surroundings(kind):
    """Sky above and warm ground below, for a polished stone to reflect.
    None of it is in the picture: the film is transparent."""
    world = bpy.data.worlds.new("outdoors")
    world.use_nodes = True
    tree = world.node_tree
    split = tree.nodes.new("ShaderNodeSeparateXYZ")
    tree.links.new(tree.nodes.new("ShaderNodeTexCoord").outputs["Generated"], split.inputs[0])
    shift = tree.nodes.new("ShaderNodeMapRange")
    shift.inputs["From Min"].default_value = -1.0
    tree.links.new(split.outputs["Z"], shift.inputs["Value"])
    sky = ramp(tree, shift.outputs["Result"], [
        (0.0, linear("4a3a2c")), (0.46, linear("7a6a58")), (0.54, linear("f2ead8")),
        # Blue sky in gold comes out green, so gold gets a sunset.
        (1.0, linear("ffd9a0" if kind == "gold" else "7fb2e8"))])
    tree.links.new(sky, tree.nodes["Background"].inputs["Color"])
    tree.nodes["Background"].inputs["Strength"].default_value = 0.95 if kind == "gold" else 0.55
    bpy.context.scene.world = world


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) < 2 or args[0] not in KINDS:
        print(__doc__)
        return 2
    kind, outdir = args[0], args[1]
    base.clear_scene()
    rock = KINDS[kind]()
    base.build_camera_and_lights()
    surroundings(kind)
    base.configure_render(outdir)
    scene = bpy.context.scene
    scene.cycles.samples = 48
    scene.view_settings.view_transform = "Standard"
    for lamp in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        # Standard shows light as it is; make_boulder's lamps are set for AgX,
        # which holds bright things back.
        lamp.data.energy *= 0.54 if kind == "marble" else 0.42
    only = [int(a) for a in args[2:]]
    for index in range(base.FRAMES):
        if only and index not in only:
            continue
        rock.rotation_euler = (0.0, index * math.tau / base.FRAMES, 0.0)
        scene.render.filepath = os.path.join(outdir, "frame_%02d.png" % index)
        bpy.ops.render.render(write_still=True)
    print("RENDERED %s" % kind)
    return 0


if __name__ == "__main__":
    sys.exit(main())
