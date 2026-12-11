#!/usr/bin/env python3
"""Pack rendered frames into one sprite sheet.

    python tools/blender/pack_sheet.py <framedir> <out.png> [columns]

Separate from the Blender script on purpose: Blender's bundled Python has no
Pillow, and re-rendering 32 frames to change how they are laid out would be
absurd. The frames are the expensive artefact; the sheet is cheap.

Checks, rather than assumes, that every frame is the same size and that the
alpha channel actually survived - a sheet of opaque black squares composites
over the sky as a row of black squares, and looks like a game bug rather
than an export mistake.
"""

import os
import sys

from PIL import Image


def _report_edges(names: list, frames: list) -> None:
    """Say which tile edges the art touches, and how full each tile is.

    Art that runs off the edge of its tile is CLIPPED, and clipping is close
    to invisible once the sprite is twenty pixels tall in the game - it just
    looks like the artist drew a flat-sided bush. Reporting it here, where
    the frames are still full size, is the only cheap moment to catch it.

    Touching an edge is not always wrong: the scatter sheets are rendered
    with the ground plane ON the bottom edge on purpose. So this reports
    rather than fails, and the caller reads it.
    """
    print("edges touched (L R T B) and how much of the tile the art fills:")
    for name, frame in zip(names, frames):
        alpha = frame.getchannel("A")
        box = alpha.getbbox()
        if box is None:
            print("  %s  EMPTY - nothing rendered" % name)
            continue
        left, top, right, bottom = box
        touched = "".join((
            "L" if left == 0 else "-",
            "R" if right == frame.width else "-",
            "T" if top == 0 else "-",
            "B" if bottom == frame.height else "-",
        ))
        print("  %s  %s  art %dx%d of %dx%d" % (
            name, touched, right - left, bottom - top, frame.width, frame.height,
        ))


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    framedir, out = sys.argv[1], sys.argv[2]
    columns = int(sys.argv[3]) if len(sys.argv) > 3 else 8

    names = sorted(n for n in os.listdir(framedir) if n.endswith(".png"))
    if not names:
        print("no frames in " + framedir)
        return 1

    frames = [Image.open(os.path.join(framedir, n)).convert("RGBA") for n in names]
    tile_w, tile_h = frames[0].size
    for name, frame in zip(names, frames):
        if frame.size != (tile_w, tile_h):
            print("frame %s is %s, expected %s" % (name, frame.size, (tile_w, tile_h)))
            return 1

    # If nothing is transparent the film was not rendered with alpha.
    alpha_min = min(frame.getchannel("A").getextrema()[0] for frame in frames)
    if alpha_min != 0:
        print("no transparent pixels found - film_transparent was off")
        return 1

    _report_edges(names, frames)

    rows = (len(frames) + columns - 1) // columns
    sheet = Image.new("RGBA", (columns * tile_w, rows * tile_h), (0, 0, 0, 0))
    for index, frame in enumerate(frames):
        x = (index % columns) * tile_w
        y = (index // columns) * tile_h
        sheet.paste(frame, (x, y))

    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    sheet.save(out)
    print("wrote %s  %dx%d  %d frames, %d cols x %d rows, tile %dx%d" % (
        out, sheet.width, sheet.height, len(frames), columns, rows, tile_w, tile_h,
    ))

    # The engine tints this grey render with each boulder's body colour,
    # which MULTIPLIES. Without dividing the render's own grey back out the
    # rock comes out far darker than intended. These two numbers are what
    # boulder_2d.gd's SHEET_MEAN and SHEET_PEAK must be set to; re-render
    # the rock and they change.
    rgb = sheet.convert("RGBA")
    pixels = list(rgb.get_flattened_data() if hasattr(rgb, "get_flattened_data")
                  else rgb.getdata())
    lit = [(r + g + b) / 3.0 / 255.0 for (r, g, b, a) in pixels if a > 200]
    if lit:
        print("SHEET_MEAN = %.3f" % (sum(lit) / len(lit)))
        print("SHEET_PEAK = %.3f" % max(lit))
    return 0


if __name__ == "__main__":
    sys.exit(main())
