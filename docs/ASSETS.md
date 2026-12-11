# Custom assets, made in Blender

The boulder is modelled and rendered in Blender rather than drawn with
`draw_circle`. Everything is scripted, so there is no `.blend` file anybody
has to open and no binary nobody can diff: the model is Python, and the
sprite sheet is regenerated from it.

## Making it

```
blender --background --python tools/blender/make_boulder.py -- <framedir>
python tools/blender/pack_sheet.py <framedir> assets/sprites/boulder_roll.png 8
```

The first renders 32 frames; the second packs them into one 2048×1024 sheet,
8 columns by 4 rows, 256 px a tile. On this machine the render takes about
40 seconds on the CPU.

Blender was found at the Steam install. Any Blender 5.x should work; the
script avoids the Principled BSDF socket names that move between versions by
setting the optional ones through `_set_if_present`.

## Why a rotation sequence, and not one sprite rotated in the engine

Rotating a single sprite in 2D turns the **shading** with the rock, so the
lit side swings around as it rolls and it reads as a spinning picture rather
than a rolling stone. The frames are a real rotation about the view axis with
the light left where it is, so the highlight stays up.

32 frames is one full roll. `boulder_2d.gd` picks the frame from `spin`,
which is already tracked in radians for exactly this purpose.

## Why it is faceted

Subdivision 4, not 5, and flat shading on every polygon. The rest of the game
is flat-shaded low-poly — the hill, the mountains, the clouds — and a smooth
high-poly rock rendered into it looks like a photograph pasted onto a vector
drawing. Bigger triangles catch the light the way the hill's facets do.

Two scales of displacement: a coarse one for the overall lumpiness and a fine
one for grain. One scale alone gives either a golf ball or melted wax.

## The brightness constants, which are not optional

The sheet is rendered **neutral grey** so that one sheet serves every boulder
type: `BoulderCatalog` gives each a body colour and the engine tints with it.

Tinting multiplies. Granite's body colour is about 0.46, the render's mean is
0.556, and the first version therefore drew the rock at 0.26 — a black hole
where a stone should be. `boulder_2d.gd` divides that grey back out:

| constant | value | what it is |
|---|---|---|
| `SHEET_MEAN` | 0.556 | mean brightness of the sheet's opaque pixels |
| `SHEET_PEAK` | 0.753 | brightest opaque pixel |

`SHEET_MEAN` puts the mid-tone where the old flat drawing sat. `SHEET_PEAK`
caps the gain so a pale boulder cannot clip to white.

**`pack_sheet.py` prints both after every render.** Re-render the rock and
these change; copy the printed numbers into `boulder_2d.gd`.

`SPRITE_SPAN` must likewise match the Blender camera's `ortho_scale`. It is
the width of world each tile covers, in rock radii; get it wrong and the
sprite silently scales away from the collision radius it is supposed to
represent.

## Checks worth keeping

`pack_sheet.py` refuses to write a sheet whose frames differ in size, or that
has **no transparent pixels at all** — that means `film_transparent` was off,
and the result composites over the sky as a grid of black squares. That looks
like a game bug rather than an export mistake, so it is caught at the source.

## The fallback

`_draw()` keeps the original flat drawing and uses it if the texture is
missing. The sheet is a build artefact; losing it should cost the look of the
rock, not the game.

## Not done

Only the boulder is a rendered asset. These are still drawn in code:

- **The climber** — a two-bone IK figure in `climber.gd`. Rendering him would
  mean a sprite per pose, or baking the IK into an animation, which is a
  much larger job than a rotating rock.
- **The hill, mountains, clouds and grass** — flat polygons in `terrain_view.gd`
  and `sky_view.gd`. They are generated from the slope's geometry and would
  have to stay procedural, so any Blender contribution would be tiling
  textures rather than sprites.
- **Scatter props** — rocks and debris along the hillside would reuse
  `make_boulder.py` almost unchanged, with a different seed per prop. This is
  the cheapest next asset by a wide margin.
