#!/usr/bin/env python3
"""One small picture of each boulder, for the shop.

    python tools/blender/pack_boulder_icons.py

Cut from the sheets already in assets/sprites, in UpgradeIcons.BOULDER_ORDER.
Granite's sheet is grey and tinted by the game, so it is tinted here as well,
and rather paler than in the game: the shop behind it is nearly black.
"""
from PIL import Image

TILE, SMALL = 256, 128
SPRITES = "assets/sprites/"
GRANITE = (0.80, 0.755, 0.72)

out = Image.new("RGBA", (SMALL * 5, SMALL), (0, 0, 0, 0))
for index, kind in enumerate(("roll", "marble", "gold", "crystal", "meteorite")):
    rock = Image.open(SPRITES + "boulder_%s.png" % kind).convert("RGBA").crop((0, 0, TILE, TILE))
    if kind == "roll":
        r, g, b, a = rock.split()
        r, g, b = (band.point(lambda v, m=m: round(v * m)) for band, m in zip((r, g, b), GRANITE))
        rock = Image.merge("RGBA", (r, g, b, a))
    out.paste(rock.resize((SMALL, SMALL), Image.LANCZOS), (index * SMALL, 0))
out.save(SPRITES + "boulder_icons.png")
print("wrote boulder_icons.png")
