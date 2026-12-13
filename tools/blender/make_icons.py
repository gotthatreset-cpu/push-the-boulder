"""Model a small picture of every upgrade, for the shop and the bottom bar.

    blender --background --python tools/blender/make_icons.py -- <outdir> [icon ...]
    python tools/blender/pack_sheet.py <outdir> assets/sprites/icons.png 8

One 128 px tile each, IN COLOUR, in the order of ICONS at the bottom, which is
the order UpgradeIcons.ORDER in scripts/ui/upgrade_icons.gd has to keep. Each is
modelled in a 1 x 1 square standing on z = 0, and has to be told apart at thirty
pixels: one thing, big, and not two.
"""

import math
import os
import random
import sys

import bpy  # type: ignore  # provided by Blender, not pip
from mathutils import Vector  # type: ignore

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_scatter as base  # noqa: E402
from make_props import PARTS, ball, block, paint, rod, sheet_of, wheel  # noqa: E402

TILE = 128
SKIN, DARK_SKIN = "e8a97c", "c98457"
STEEL, IRON, WOOD = "c3ccd8", "5b6470", "8a5c34"
RED, GREEN, BLUE, GOLD = "e0523c", "6cc04f", "4c9be8", "f2bf3a"
LEATHER, ROPE, WHITE, STONE = "9a6236", "d8b878", "f4f1ea", "8d8780"
PURPLE = "a56cf0"


def lit(obj, colour, strength=1.6):
    """Make a part give off its own light."""
    obj.data.materials.clear()
    PARTS.pop()
    return paint(obj, colour, 0.5, strength)


def slab(points, colour, thick=0.16, y=0.0):
    """A flat shape, given as (x, z) going round, with some thickness to it."""
    count = len(points)
    front = [(x, y - thick / 2, z) for x, z in points]
    back = [(x, y + thick / 2, z) for x, z in points]
    sides = [(k, (k + 1) % count, count + (k + 1) % count, count + k) for k in range(count)]
    return sheet_of(front + back,
                    [tuple(range(count)), tuple(reversed(range(count, 2 * count)))] + sides,
                    colour)


def ring(at, radius, thick, colour, start=0.0, end=math.tau, steps=18, y=0.0, squash=1.0):
    points = []
    for k in range(steps + 1):
        a = start + (end - start) * k / steps
        points.append(Vector((at[0] + math.cos(a) * radius, y,
                              at[1] + math.sin(a) * radius * squash)))
    for a, b in zip(points, points[1:]):
        rod(a, b, thick, colour, sides=6)
    return points


def arrow(start, end, colour, thick=0.055, head=0.15, y=-0.12):
    a, b = Vector((start[0], y, start[1])), Vector((end[0], y, end[1]))
    way = (b - a).normalized()
    rod(a, b - way * head * 0.9, thick, colour)
    rod(b - way * head, b, head * 0.75, colour, 0.0)


def rock(at, size, colour=STONE, seed=1):
    obj = ball((at[0], at[2] if len(at) > 2 else 0.0, at[1]), size, colour, detail=2)
    rng = random.Random(seed)
    for vertex in obj.data.vertices:
        vertex.co *= rng.uniform(0.94, 1.04)
    return obj


def star(at, size, colour, y=-0.1, thick=0.12, points=5, inner=0.45):
    ringed = []
    for k in range(points * 2):
        a = math.pi / 2 + k * math.pi / points
        r = size if k % 2 == 0 else size * inner
        ringed.append((at[0] + math.cos(a) * r, at[1] + math.sin(a) * r))
    count = len(ringed)
    front = [(x, y - thick / 4, z) for x, z in ringed] + [(at[0], y - thick, at[1])]
    back = [(x, y + thick / 4, z) for x, z in ringed]
    faces = [(k, (k + 1) % count, count) for k in range(count)]
    faces += [(k, (k + 1) % count, count + 1 + (k + 1) % count, count + 1 + k)
              for k in range(count)]
    return sheet_of(front + back, faces, colour)


def bolt(at, size, colour, y=-0.15):
    shape = [(0.10, 0.50), (-0.26, -0.04), (-0.03, -0.04), (-0.12, -0.50), (0.28, 0.12),
             (0.04, 0.12)]
    points = [(at[0] + x * size, at[1] + z * size) for x, z in shape]
    front = [(x, y - 0.05, z) for x, z in points]
    back = [(x, y + 0.05, z) for x, z in points]
    sides = [(k, (k + 1) % 6, 6 + (k + 1) % 6, 6 + k) for k in range(6)]
    return sheet_of(front + back, [(0, 1, 2, 5), (2, 3, 4, 5)] + sides, colour)


def drop(at, size, colour, y=-0.1):
    ball((at[0], y, at[1]), size, colour)
    rod((at[0], y, at[1] + size * 0.35), (at[0], y, at[1] + size * 2.1), size * 0.93, colour, 0.0)


def flexed(skin=SKIN, sleeve=None, size=1.0):
    """An arm bent to show the muscle."""
    elbow, shoulder, wrist = Vector((-0.28, 0, 0.22)), Vector((0.34, 0, 0.24)), \
        Vector((-0.20, 0, 0.68))
    rod(shoulder, elbow, 0.15 * size, skin, 0.12 * size)
    ball((0.02, -0.02, 0.36), 0.185 * size, skin, (1.15, 0.9, 0.95))
    ball(elbow, 0.125 * size, skin)
    rod(elbow, wrist, 0.125 * size, skin, 0.085 * size)
    ball((-0.14, -0.02, 0.80), 0.135 * size, skin, (1.1, 1, 0.95))
    for k in range(4):
        ball((-0.05, -0.12 + k * 0.07, 0.83 - abs(k - 1.5) * 0.02), 0.052 * size, skin)
    if sleeve:
        rod((0.20, 0, 0.24), (0.44, 0, 0.25), 0.185, sleeve, 0.20)


def hand(colour=SKIN, spread=1.0, cuff=None, at=(0.0, 0.0), size=1.0, y=0.0):
    """An open hand, palm to us."""
    x0, z0 = at

    def p(x, z, dy=0.0):
        return (x0 + x * size, y + dy, z0 + z * size)
    block(p(0, 0.36), (0.36 * size, 0.13 * size, 0.32 * size), colour)
    rod(p(0, 0.04), p(0, 0.26), 0.13 * size, colour, 0.15 * size)
    for k, long in enumerate((0.27, 0.35, 0.34, 0.26)):
        x = -0.145 + k * 0.097
        lean = (k - 1.5) * 0.055 * spread
        rod(p(x, 0.50), p(x + lean, 0.52 + long), 0.050 * size, colour, 0.040 * size)
        ball(p(x + lean, 0.52 + long), 0.042 * size, colour)
    rod(p(0.14, 0.30), p(0.36, 0.50), 0.062 * size, colour, 0.045 * size)
    ball(p(0.36, 0.50), 0.047 * size, colour)
    if cuff:
        rod(p(0, 0.02), p(0, 0.16), 0.175 * size, cuff)


def boot(colour, sole="3a2c22", at=(0.0, 0.0), size=1.0, y=0.0):
    x0, z0 = at

    def p(x, z):
        return (x0 + x * size, y, z0 + z * size)
    rod(p(-0.16, 0.26), p(-0.18, 0.86), 0.165 * size, colour, 0.185 * size)
    ball(p(-0.13, 0.25), 0.185 * size, colour)
    ball(p(0.20, 0.20), 0.155 * size, colour, (1.25, 1.05, 0.9))
    rod(p(-0.12, 0.26), p(0.18, 0.21), 0.17 * size, colour, 0.15 * size)
    block(p(0.03, 0.06), (0.74 * size, 0.36 * size, 0.09 * size), sole)
    rod(p(-0.18, 0.80), p(-0.18, 0.90), 0.205 * size, WHITE)
    for k in range(3):
        rod((x0 + (-0.04 + k * 0.07) * size, y - 0.17 * size, z0 + (0.52 - k * 0.09) * size),
            (x0 + (0.06 + k * 0.07) * size, y - 0.15 * size, z0 + (0.56 - k * 0.09) * size),
            0.018, WHITE)


def lungs(colour, dark):
    for s in (-1, 1):
        ball((s * 0.23, 0, 0.36), 0.22, colour, (0.82, 0.8, 1.45))
        ball((s * 0.27, 0, 0.20), 0.19, colour, (0.95, 0.8, 0.9))
        rod((0, -0.02, 0.66), (s * 0.20, -0.10, 0.48), 0.045, dark)
    rod((0, -0.02, 0.62), (0, -0.02, 0.97), 0.062, dark)


def pack(colour, trim, tall=0.62):
    block((0, 0, 0.10 + tall / 2), (0.60, 0.34, tall), colour)
    rod((-0.30, 0, 0.12 + tall), (0.30, 0, 0.12 + tall), 0.17, trim)
    block((0, -0.22, 0.28), (0.40, 0.14, 0.26), trim)
    block((0, -0.30, 0.33), (0.10, 0.03, 0.10), GOLD)
    for s in (-1, 1):
        block((s * 0.20, -0.19, 0.10 + tall * 0.75), (0.07, 0.04, tall * 0.5), trim)


# ------------------------------------------------------------------ strength

def str_shoulder():
    rod((-0.34, 0, 0.02), (-0.30, 0, 0.52), 0.21, RED, 0.25)
    ball((-0.14, 0, 0.60), 0.27, RED)
    rod((-0.06, 0, 0.58), (0.10, 0, 0.30), 0.13, SKIN)
    arrow((0.06, 0.66), (0.48, 0.66), GOLD, 0.07, 0.20, -0.2)


def str_core():
    """A chest and six muscles, belted."""
    slab([(-0.40, 0.92), (0.40, 0.92), (0.34, 0.60), (0.24, 0.20), (-0.24, 0.20), (-0.34, 0.60)],
         SKIN, 0.26)
    for s in (-1, 1):
        ball((s * 0.165, -0.12, 0.76), 0.165, "f0b98e", (1.05, 0.5, 0.80))
        for row in range(3):
            ball((s * 0.088, -0.13, 0.53 - row * 0.125), 0.082, "f0b98e", (1.0, 0.5, 0.70))
        rod((s * 0.40, 0, 0.84), (s * 0.45, 0, 0.50), 0.09, SKIN, 0.07)
    block((0, 0, 0.12), (0.56, 0.34, 0.16), RED)
    block((0, -0.18, 0.12), (0.16, 0.04, 0.13), GOLD)


def str_legs():
    rod((-0.22, 0, 0.94), (0.14, 0, 0.56), 0.19, RED, 0.135)
    ball((0.14, 0, 0.56), 0.135, SKIN)
    rod((0.14, 0, 0.56), (-0.10, 0, 0.16), 0.125, SKIN, 0.075)
    ball((0.00, 0, 0.42), 0.12, SKIN, (1, 1, 1.4))
    block((0.02, 0, 0.07), (0.40, 0.22, 0.14), "3c4450")


def str_topspin():
    rock((0, 0.46), 0.32, STONE)
    points = ring((0, 0.46), 0.43, 0.040, GOLD, math.radians(160), math.radians(20), 12, -0.1)
    end = points[-1]
    rod(end + Vector((-0.04, 0, 0.11)), end + Vector((0.06, 0, -0.17)), 0.13, GOLD, 0.0)


def str_back():
    for k in range(5):
        z = 0.12 + k * 0.19
        x = 0.06 * math.sin(k * 0.9)
        block((x, 0, z), (0.30 - k * 0.018, 0.22, 0.13), WHITE)
        for s in (-1, 1):
            rod((x + s * 0.12, 0, z), (x + s * 0.34, 0, z - 0.05), 0.05, WHITE, 0.02)
        ball((x, -0.02, z + 0.095), 0.09, "7fb6e6", (1.2, 1, 0.4))


def str_wrists():
    rod((0, 0, 0.02), (0, 0, 0.52), 0.155, SKIN, 0.125)
    rod((0, 0, 0.20), (0, 0, 0.46), 0.195, STEEL, 0.175, 10, 0.3)
    for z in (0.24, 0.42):
        rod((0, 0, z - 0.02), (0, 0, z + 0.02), 0.215, GOLD, 0.20, 10)
    ball((0, 0, 0.66), 0.20, SKIN, (1.1, 0.9, 1))
    for k in range(4):
        ball((-0.15 + k * 0.10, -0.12, 0.74), 0.068, SKIN)


def str_grind():
    """A whetstone, and sparks off it."""
    wheel((-0.06, 0, 0.46), 0.34, 0.16, STONE)
    wheel((-0.06, -0.02, 0.46), 0.08, 0.22, IRON)
    for s in (-1, 1):
        rod((-0.06, 0.06, 0.46), (-0.06 + s * 0.28, 0.1, 0.02), 0.035, WOOD)
    for angle, long in ((62, 0.20), (40, 0.26), (20, 0.20), (2, 0.14)):
        a = math.radians(angle)
        start = Vector((0.24, -0.1, 0.62))
        way = Vector((math.cos(a), 0, math.sin(a)))
        lit(rod(start + way * 0.04, start + way * (0.04 + long), 0.028, GOLD, 0.008), "ffcf3a")


def str_deadlift():
    rod((-0.48, 0, 0.42), (0.48, 0, 0.42), 0.030, STEEL, roughness=0.3)
    for s in (-1, 1):
        for x, r, colour in ((0.25, 0.36, RED), (0.35, 0.28, "3d4450"), (0.43, 0.18, GOLD)):
            rod((s * (x - 0.045), 0, 0.42), (s * (x + 0.045), 0, 0.42), r, colour, sides=16)


def str_overdrive():
    wheel((0, 0.05, 0.50), 0.46, 0.10, "2d3340", sides=24)
    for k in range(9):
        a = math.radians(215 - k * 31)
        colour = GREEN if k < 4 else GOLD if k < 6 else RED
        inner, outer = 0.31, 0.41
        rod((math.cos(a) * inner, -0.06, 0.50 + math.sin(a) * inner),
            (math.cos(a) * outer, -0.06, 0.50 + math.sin(a) * outer), 0.035, colour)
    a = math.radians(-18)
    rod((0, -0.09, 0.50), (math.cos(a) * 0.33, -0.09, 0.50 + math.sin(a) * 0.33), 0.045, WHITE,
        0.012)
    ball((0, -0.09, 0.50), 0.075, RED)


def str_titan():
    """The one who holds the whole world up."""
    for s in (-1, 1):
        rod((s * 0.12, 0, 0.30), (s * 0.20, 0, 0.02), 0.075, GOLD, 0.06)
        rod((s * 0.17, 0, 0.44), (s * 0.33, 0, 0.60), 0.065, GOLD, 0.05)
        ball((s * 0.17, 0, 0.44), 0.085, GOLD)
    rod((0, 0, 0.26), (0, 0, 0.46), 0.12, GOLD, 0.17)
    ball((0, -0.12, 0.50), 0.085, GOLD)
    rock((0, 0.76), 0.25, STONE)


def str_myth():
    """A laurel."""
    for s in (-1, 1):
        for k in range(7):
            a = math.radians(-78 + k * 25)
            at = Vector((s * math.cos(a) * 0.36, 0, 0.50 + math.sin(a) * 0.38))
            leaf = ball(at, 0.105, GOLD, (0.48, 0.4, 1.15))
            leaf.rotation_euler = (0, s * (math.radians(48) - a), 0)
    bolt((0, 0.50), 0.56, WHITE)


# ----------------------------------------------------------------- endurance

def end_lungs():
    lungs("e8788a", "f3b9c0")


def end_pace():
    wheel((0, 0, 0.42), 0.38, 0.14, STEEL, 0.3, 24)
    wheel((0, -0.08, 0.42), 0.31, 0.03, WHITE, sides=24)
    rod((0, 0, 0.78), (0, 0, 0.90), 0.06, STEEL)
    rod((-0.09, 0, 0.92), (0.09, 0, 0.92), 0.05, STEEL)
    rod((0, -0.12, 0.42), (0, -0.12, 0.66), 0.028, "2d3340")
    rod((0, -0.12, 0.42), (0.17, -0.12, 0.34), 0.028, RED)
    ball((0, -0.12, 0.42), 0.045, "2d3340")


def end_recover():
    """Footprints he has left before."""
    for x, z, lean in ((-0.20, 0.06, 0.25), (0.16, 0.44, 0.25)):
        ball((x + 0.10, 0, z + 0.30), 0.155, GREEN, (0.85, 0.4, 1.15), lean)
        ball((x + 0.02, 0, z + 0.08), 0.105, GREEN, (0.95, 0.4, 1.0), lean)
        for k in range(4):
            ball((x + 0.02 + k * 0.075, 0, z + 0.52 - k * 0.035), 0.042, GREEN)


def end_grit_teeth():
    for row, way in ((0.64, -1), (0.36, 1)):
        for k in range(5):
            x = (k - 2) * 0.165
            block((x, -0.02 + abs(k - 2) * 0.04, row), (0.15, 0.18, 0.24), WHITE, roughness=0.3)
        rod((-0.44, 0.04, row - way * 0.18), (0.44, 0.04, row - way * 0.18), 0.095, RED)


def end_capacity():
    lungs("6fb8ea", "bfe2f8")
    slab([(-0.20, 0.10), (0.0, 0.44), (0.20, 0.10)], WHITE, 0.10, -0.26)


def end_efficiency():
    """A leaf: nothing wasted."""
    ball((0.02, 0, 0.54), 0.30, GREEN, (0.75, 0.34, 1.35), 0.62)
    rod((-0.36, -0.06, 0.08), (0.28, -0.12, 0.84), 0.030, "dff0c8", 0.012)
    for k, t in enumerate((0.35, 0.52, 0.69)):
        at = Vector((-0.36 + 0.64 * t, -0.11, 0.08 + 0.76 * t))
        rod(at, at + Vector((0.17, 0, 0.02)), 0.018, "dff0c8", 0.006)
        rod(at, at + Vector((-0.02, 0, 0.20)), 0.018, "dff0c8", 0.006)


def end_second_wind():
    for z, x, long, curl in ((0.68, 0.18, 0.60, 0.15), (0.45, 0.30, 0.74, 0.0),
                             (0.22, 0.10, 0.46, -0.13)):
        rod((x - long, 0, z), (x, 0, z), 0.048, "bfe9ff", 0.048)
        if curl:
            up = 1 if curl > 0 else -1
            ring((x, z + curl), abs(curl), 0.045, "bfe9ff", -math.pi / 2 * up,
                 math.pi * 0.85 * up, 10)
    ball((0.30, 0, 0.45), 0.05, "bfe9ff")


def end_marathon():
    """A medal."""
    for s in (-1, 1):
        rod((s * 0.24, 0.02, 0.98), (0, 0.02, 0.50), 0.085, RED if s > 0 else BLUE, sides=4)
    wheel((0, -0.04, 0.32), 0.29, 0.10, GOLD, 0.3, 20)
    star((0, 0.32), 0.19, WHITE, -0.12)


def end_reserves():
    """A flask with plenty left in it."""
    rod((0, 0, 0.04), (0, 0, 0.64), 0.25, BLUE, sides=12)
    rod((0, 0, 0.64), (0, 0, 0.76), 0.25, BLUE, 0.11, 12)
    rod((0, 0, 0.76), (0, 0, 0.92), 0.12, WHITE)
    drop((0, 0.28), 0.10, WHITE, -0.24)
    rod((0, 0, 0.60), (0, 0, 0.63), 0.262, STEEL, sides=12)


def end_tireless():
    """A heart that is going to keep going."""
    for s in (-1, 1):
        ball((s * 0.18, 0, 0.60), 0.235, RED, (1, 0.7, 1))
    slab([(-0.40, 0.54), (0.0, 0.06), (0.40, 0.54), (0.2, 0.62), (-0.2, 0.62)], RED, 0.26)
    for a, b in (((-0.42, 0.50), (-0.14, 0.50)), ((-0.14, 0.50), (-0.04, 0.72)),
                 ((-0.04, 0.72), (0.08, 0.34)), ((0.08, 0.34), (0.16, 0.50)),
                 ((0.16, 0.50), (0.42, 0.50))):
        rod((a[0], -0.23, a[1]), (b[0], -0.23, b[1]), 0.030, WHITE)


def end_eternal():
    """Round and round, for ever."""
    points = []
    for k in range(33):
        a = k * math.tau / 32
        points.append(Vector((math.cos(a) * 0.43, math.sin(a) * 0.05,
                              0.5 + math.sin(2 * a) * 0.215)))
    for a, b in zip(points, points[1:]):
        lit(rod(a, b, 0.062, GOLD), GOLD, 0.35)


# ---------------------------------------------------------------------- grip

def grip_chalk():
    block((0, 0, 0.20), (0.62, 0.34, 0.32), WHITE, 0.10)
    block((0.06, -0.02, 0.50), (0.44, 0.28, 0.20), "dfe8f2", -0.14)
    for x, z, size in ((-0.30, 0.72, 0.07), (-0.14, 0.84, 0.09), (0.12, 0.80, 0.06),
                       (0.32, 0.72, 0.08)):
        ball((x, 0, z), size, WHITE)


def grip_stance():
    for s in (-1, 1):
        rod((0, 0, 0.62), (s * 0.33, 0, 0.10), 0.075, BLUE, 0.06)
        block((s * 0.36, 0, 0.05), (0.22, 0.18, 0.10), "2d3340")
        rod((0, 0, 0.82), (s * 0.28, 0, 0.60), 0.05, BLUE)
    rod((0, 0, 0.56), (0, 0, 0.84), 0.085, BLUE, 0.10)
    ball((0, 0, 0.94), 0.095, SKIN)


def grip_reach():
    rod((-0.48, 0, 0.42), (0.06, 0, 0.50), 0.13, BLUE, 0.10)
    ball((0.14, 0, 0.51), 0.12, SKIN, (1.2, 0.8, 1))
    for k in range(4):
        rod((0.20, -0.1 + k * 0.05, 0.60 - k * 0.055), (0.46, -0.1 + k * 0.05, 0.64 - k * 0.07),
            0.038, SKIN, 0.030)
    arrow((-0.36, 0.82), (0.44, 0.82), GOLD, 0.045, 0.16)
    arrow((0.36, 0.16), (-0.44, 0.16), GOLD, 0.045, 0.16)


def grip_catch():
    """Two hands under the stone."""
    rock((0, 0.66), 0.26, STONE)
    for s in (-1, 1):
        rod((s * 0.46, 0, 0.12), (s * 0.28, 0, 0.30), 0.10, BLUE, 0.085)
        ball((s * 0.24, -0.05, 0.34), 0.11, SKIN, (1.2, 1, 0.7))
        rod((s * 0.22, -0.08, 0.34), (s * 0.36, -0.12, 0.52), 0.045, SKIN, 0.035)
        rod((s * 0.18, -0.08, 0.32), (s * 0.02, -0.10, 0.34), 0.045, SKIN, 0.035)


def grip_calluses():
    hand(DARK_SKIN)
    for x, z in ((-0.12, 0.46), (-0.02, 0.48), (0.08, 0.47), (0.02, 0.28)):
        ball((x, -0.08, z), 0.048, "8a5231", (1, 0.6, 0.9))


def grip_anchor():
    rod((0, 0, 0.10), (0, 0, 0.78), 0.062, STEEL, roughness=0.3)
    ring((0, 0.86), 0.095, 0.040, STEEL, steps=12)
    rod((-0.22, 0, 0.64), (0.22, 0, 0.64), 0.050, STEEL, roughness=0.3)
    points = ring((0, 0.46), 0.37, 0.058, STEEL, math.radians(200), math.radians(340), 12)
    for s, end in ((-1, points[0]), (1, points[-1])):
        rod(end + Vector((s * 0.03, 0, -0.06)), end + Vector((s * 0.03, 0, 0.20)), 0.12, STEEL,
            0.0)


def grip_reflex():
    hand(SKIN, 1.6, BLUE, (-0.10, 0.0), 0.95)
    lit(bolt((0.30, 0.62), 0.52, GOLD, -0.25), "ffd23a", 0.9)


def grip_wingspan():
    """Wings."""
    for s in (-1, 1):
        for k in range(5):
            a = math.radians(64 - k * 24)
            start = Vector((s * 0.07, 0, 0.52 - k * 0.04))
            way = Vector((s * math.cos(a), 0, math.sin(a)))
            feather = ball(start + way * (0.24 - k * 0.012), 0.215 - k * 0.012,
                           WHITE if k % 2 == 0 else "cfe3f8", (0.34, 0.25, 1.0))
            feather.rotation_euler = (0, s * (math.pi / 2 - a), 0)
    ball((0, -0.06, 0.48), 0.12, BLUE, (0.8, 0.8, 1.5))


def grip_vice():
    block((-0.30, 0, 0.60), (0.16, 0.34, 0.40), BLUE)
    block((0.14, 0, 0.60), (0.16, 0.34, 0.40), BLUE)
    block((-0.06, 0, 0.30), (0.64, 0.28, 0.16), IRON)
    block((-0.06, 0, 0.10), (0.44, 0.34, 0.20), IRON)
    rod((0.22, 0, 0.60), (0.44, 0, 0.60), 0.045, STEEL)
    rod((0.43, 0, 0.42), (0.43, 0, 0.78), 0.030, STEEL)
    rock((-0.08, 0.62), 0.13, GOLD)


def grip_unshakable():
    """A shield."""
    shape = [(-0.36, 0.88), (0.0, 0.96), (0.36, 0.88), (0.35, 0.46), (0.22, 0.20), (0.0, 0.04),
             (-0.22, 0.20), (-0.35, 0.46)]
    slab(shape, STEEL, 0.12, 0.04)
    slab([(x * 0.80, 0.50 + (z - 0.50) * 0.82) for x, z in shape], BLUE, 0.12, -0.03)
    slab([(-0.20, 0.30), (0.0, 0.66), (0.20, 0.30)], WHITE, 0.10, -0.10)


def grip_inevitable():
    """Up, and up, and up."""
    for k, colour in enumerate(("2f6fb4", BLUE, "a9d6ff")):
        z = 0.12 + k * 0.27
        slab([(-0.36, z), (0.0, z + 0.26), (0.36, z), (0.36, z + 0.15), (0.0, z + 0.42),
              (-0.36, z + 0.15)], colour, 0.14, -k * 0.04)


# ---------------------------------------------------------------------- gear

def gear_boots():
    boot(LEATHER)


def gear_satchel():
    block((0, 0, 0.34), (0.72, 0.26, 0.48), LEATHER)
    block((0, -0.12, 0.48), (0.76, 0.10, 0.26), "b87a45")
    block((0, -0.19, 0.36), (0.14, 0.04, 0.12), GOLD)
    ring((0, 0.50), 0.37, 0.038, "6d4323", 0.0, math.pi, 14, 0.0, 1.15)


def gear_gloves():
    """A mitt, so that it is not one more hand."""
    ball((-0.04, 0, 0.60), 0.27, "c98a4b", (0.95, 0.6, 1.25))
    rod((-0.04, 0, 0.14), (-0.04, 0, 0.46), 0.20, "c98a4b", 0.25, 10)
    thumb = ball((0.26, -0.03, 0.50), 0.115, "c98a4b", (0.9, 0.9, 1.7))
    thumb.rotation_euler = (0, 0.62, 0)
    rod((-0.04, 0, 0.04), (-0.04, 0, 0.20), 0.25, "6d4323", 0.235, 10)
    for k in range(3):
        rod((-0.16 + k * 0.12, -0.16, 0.56), (-0.16 + k * 0.12, -0.13, 0.80), 0.018, "6d4323")


def gear_strides():
    for x, z, size, y in ((-0.18, 0.40, 0.56, 0.1), (0.12, 0.04, 0.66, -0.1)):
        boot(LEATHER, at=(x, z), size=size, y=y)
    for z in (0.16, 0.28):
        rod((-0.48, 0, z), (-0.22, 0, z), 0.024, WHITE, 0.008)


def gear_cleats():
    boot("4d5563", "2b2f38", (0.0, 0.10), 0.92)
    for k in range(5):
        x = -0.28 + k * 0.145
        rod((x, -0.06, 0.15), (x, -0.06, 0.0), 0.042, STEEL, 0.004)


def gear_ledger():
    block((0, 0, 0.50), (0.62, 0.16, 0.84), RED, 0.07)
    block((0.03, -0.02, 0.50), (0.60, 0.11, 0.77), WHITE, 0.07)
    block((-0.02, -0.07, 0.505), (0.60, 0.04, 0.84), RED, 0.07)
    for k, wide in enumerate((0.34, 0.34, 0.22)):
        block((-0.01 - (0.34 - wide) / 2, -0.10, 0.70 - k * 0.13), (wide, 0.02, 0.05), GOLD, 0.07)


def gear_harness():
    """Straps crossed over a chest, and a ring where they meet."""
    slab([(-0.34, 0.90), (-0.14, 0.96), (0.14, 0.96), (0.34, 0.90), (0.36, 0.56), (0.28, 0.06),
          (-0.28, 0.06), (-0.36, 0.56)], "3f6ea8", 0.24)
    for s in (-1, 1):
        rod((s * 0.25, -0.15, 0.95), (-s * 0.27, -0.15, 0.24), 0.062, GOLD, sides=6)
        ball((s * 0.34, 0, 0.84), 0.13, "3f6ea8")
    rod((-0.33, -0.13, 0.18), (0.33, -0.13, 0.18), 0.070, RED, sides=6)
    ring((0, 0.595), 0.095, 0.042, STEEL, steps=12, y=-0.25)


def gear_pack():
    pack("3f7f5c", "2d5c43")
    rod((-0.36, -0.06, 0.93), (0.36, -0.06, 0.93), 0.085, BLUE)


def gear_crampons():
    """A ring of teeth."""
    block((0, 0, 0.52), (0.82, 0.10, 0.10), STEEL, roughness=0.3)
    for k in range(5):
        x = -0.36 + k * 0.18
        rod((x, -0.02, 0.48), (x + (0.07 if k == 4 else 0), -0.02, 0.10), 0.066, STEEL, 0.004, 4,
            0.3)
    ring((-0.14, 0.60), 0.19, 0.040, RED, 0.0, math.pi, 10, 0.0, 1.2)
    ring((0.22, 0.60), 0.14, 0.040, RED, 0.0, math.pi, 10, 0.0, 1.2)


def gear_exosuit():
    """A robot's arm, flexing."""
    flexed(STEEL)
    for at, size in (((-0.28, -0.12, 0.22), 0.085), ((0.34, -0.12, 0.25), 0.10)):
        ball(at, size, GOLD)
    lit(ball((0.02, -0.17, 0.38), 0.075, "7fe9ff"), "7fe9ff", 1.4)
    rod((-0.14, -0.14, 0.28), (-0.12, -0.12, 0.66), 0.030, RED)


def gear_vacuum():
    """A space helmet."""
    ball((0, 0, 0.55), 0.385, WHITE)
    rim = ball((0.04, -0.30, 0.55), 0.31, GOLD, (1.0, 0.45, 0.86))
    rim.name = "rim"
    ball((0.04, -0.36, 0.55), 0.275, "1f3c6e", (1.0, 0.50, 0.84))
    ball((-0.07, -0.52, 0.64), 0.062, WHITE, (1.7, 0.3, 0.8), -0.5)
    rod((0, 0, 0.06), (0, 0, 0.20), 0.36, STEEL, 0.33, 14)
    ball((-0.40, -0.06, 0.54), 0.085, RED)
    rod((0.30, 0, 0.78), (0.40, 0, 0.98), 0.022, STEEL)
    ball((0.40, 0, 0.98), 0.045, RED)


# ------------------------------------------------------------------- helpers

def help_goat():
    """His face, looking at you."""
    coat, dark = "e2dbcc", "8a7f70"
    ball((0, 0, 0.56), 0.215, coat, (0.95, 0.9, 1.1))
    ball((0, -0.12, 0.36), 0.145, coat, (0.95, 1, 1.15))
    ball((0, -0.22, 0.28), 0.080, "e7a99c", (1.2, 0.7, 0.8))
    for s in (-1, 1):
        ball((s * 0.11, -0.20, 0.58), 0.038, "201a16")
        ear = ball((s * 0.29, 0, 0.56), 0.12, coat, (1.25, 0.4, 0.55))
        ear.rotation_euler = (0, s * 0.35, 0)
        points = [Vector((s * 0.09, 0, 0.74)), Vector((s * 0.16, 0, 0.88)),
                  Vector((s * 0.29, 0, 0.95)), Vector((s * 0.40, 0, 0.89))]
        for k in range(3):
            rod(points[k], points[k + 1], 0.060 - k * 0.013, dark, 0.046 - k * 0.014)
    rod((0, -0.14, 0.24), (0, -0.14, 0.04), 0.055, dark, 0.008)


def help_villagers():
    for x, y, z, coat, hat in ((-0.27, 0.12, 0.10, "4f8f6a", "c9a35a"),
                               (0.27, 0.12, 0.10, "b5573f", "5f6f8f"),
                               (0.0, -0.12, 0.0, "4c76b5", "8a5c34")):
        rod((x, y, z), (x, y, z + 0.42), 0.20, coat, 0.12)
        ball((x, y, z + 0.54), 0.135, SKIN)
        rod((x, y, z + 0.61), (x, y, z + 0.64), 0.19, hat)
        rod((x, y, z + 0.62), (x, y, z + 0.76), 0.12, hat, 0.08)


def help_pulley():
    wheel((0, 0, 0.60), 0.30, 0.14, WOOD)
    wheel((0, -0.01, 0.60), 0.21, 0.18, "a87442")
    wheel((0, -0.02, 0.60), 0.06, 0.24, STEEL)
    rod((0, 0, 0.88), (0, 0, 0.99), 0.05, IRON)
    for s, low in ((-1, 0.04), (1, 0.26)):
        rod((s * 0.30, -0.02, 0.60), (s * 0.30, -0.02, low), 0.035, ROPE)
    ring((0, 0.60), 0.31, 0.035, ROPE, 0.0, math.pi, 14, -0.02)
    rod((0.30, -0.02, 0.28), (0.30, -0.02, 0.18), 0.045, STEEL)
    ring((0.30, 0.10), 0.08, 0.030, STEEL, math.radians(90), math.radians(-160), 8, -0.02)


def help_arm():
    block((-0.22, 0, 0.09), (0.42, 0.34, 0.18), IRON)
    rod((-0.24, 0, 0.18), (-0.10, 0, 0.62), 0.085, GOLD, 0.07)
    ball((-0.10, 0, 0.64), 0.10, IRON)
    rod((-0.10, 0, 0.64), (0.24, 0, 0.78), 0.070, GOLD, 0.055)
    ball((0.24, 0, 0.78), 0.075, IRON)
    for s in (-1, 1):
        rod((0.26, 0, 0.76), (0.33 + s * 0.10, 0, 0.62), 0.036, STEEL)
        rod((0.33 + s * 0.10, 0, 0.62), (0.33 + s * 0.02, 0, 0.48), 0.036, STEEL, 0.014)


def help_rockets():
    way = Vector((0.60, 0, 0.80)).normalized()
    side = Vector((-way.z, 0, way.x))
    foot = Vector((-0.14, 0, 0.28))
    rod(foot, foot + way * 0.50, 0.145, WHITE, 0.135, 12)
    rod(foot + way * 0.50, foot + way * 0.76, 0.140, RED, 0.0, 12)
    ball(foot + way * 0.34 + Vector((0, -0.12, 0)), 0.065, BLUE)
    for s in (-1, 1):
        points = [foot + side * s * 0.12, foot + side * s * 0.30 - way * 0.12,
                  foot + side * s * 0.12 + way * 0.24]
        slab([(p.x, p.z) for p in points], RED, 0.05)
    lit(rod(foot, foot - way * 0.30, 0.115, GOLD, 0.0), "ff9a2a", 1.8)
    lit(rod(foot + Vector((0, -0.1, 0)), foot - way * 0.18 + Vector((0, -0.1, 0)), 0.065, WHITE,
            0.0), "fff0a8", 2.0)


ICONS = (
    str_shoulder, str_core, str_legs, str_topspin, str_back, str_wrists, str_grind, str_deadlift,
    str_overdrive, str_titan, str_myth,
    end_lungs, end_pace, end_recover, end_grit_teeth, end_capacity, end_efficiency,
    end_second_wind, end_marathon, end_reserves, end_tireless, end_eternal,
    grip_chalk, grip_stance, grip_reach, grip_catch, grip_calluses, grip_anchor, grip_reflex,
    grip_wingspan, grip_vice, grip_unshakable, grip_inevitable,
    gear_boots, gear_satchel, gear_gloves, gear_strides, gear_cleats, gear_ledger, gear_harness,
    gear_pack, gear_crampons, gear_exosuit, gear_vacuum,
    help_goat, help_villagers, help_pulley, help_arm, help_rockets,
)


def light_for_icons():
    for obj in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(obj, do_unlink=True)
    for name, energy, tilt, turn in (("key", 3.4, 50, -38), ("rim", 1.5, 75, 120),
                                     ("fill", 0.9, 80, 40)):
        data = bpy.data.lights.new(name, type="SUN")
        data.energy = energy
        lamp = bpy.data.objects.new(name, data)
        lamp.rotation_euler = (math.radians(tilt), 0, math.radians(turn))
        bpy.context.collection.objects.link(lamp)
    world = bpy.data.worlds.new("air")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.30, 0.31, 0.36, 1)
    bpy.context.scene.world = world


def main() -> int:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not args:
        print(__doc__)
        return 2
    outdir, only = args[0], args[1:]
    base.clear_scene()
    base.build_camera_and_lights(1.06, 1.06)
    light_for_icons()
    base.configure_render(outdir, (TILE, TILE))
    bpy.context.scene.cycles.samples = 24
    bpy.context.scene.view_settings.view_transform = "Standard"
    camera = bpy.context.scene.camera
    camera.location.z -= 0.03
    for index, job in enumerate(ICONS):
        if only and job.__name__ not in only:
            continue
        job()
        bpy.context.scene.render.filepath = os.path.join(outdir, "icon_%02d.png" % index)
        bpy.ops.render.render(write_still=True)
        base._delete(list(PARTS))
        PARTS.clear()
    print("RENDERED %d icons: %s" % (len(ICONS), " ".join(i.__name__ for i in ICONS)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
