# Custom assets, made in Blender

Three sheets so far: the boulder, the hillside plants and the loose rock
bedded into the slope. The boulder is modelled and rendered in Blender rather than drawn with
`draw_circle`. Everything is scripted, so there is no `.blend` file anybody
has to open and no binary nobody can diff: the model is Python, and the
sprite sheet is regenerated from it.

## Making the boulder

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

The scatter sheets use the same correction through `SpriteTint`, which is
where the arithmetic now lives — one grey-render problem, one place that
solves it, three sheets that need it.

`SPRITE_SPAN` must likewise match the Blender camera's `ortho_scale`. It is
the width of world each tile covers, in rock radii; get it wrong and the
sprite silently scales away from the collision radius it is supposed to
represent.

## The scatter: plants and hillside rock

```
blender --background --python tools/blender/make_scatter.py -- plants <dir>
python tools/blender/pack_sheet.py <dir> assets/sprites/scatter_plants.png 4

blender --background --python tools/blender/make_scatter.py -- rocks <dir>
python tools/blender/pack_sheet.py <dir> assets/sprites/scatter_rocks.png 4
```

Eight variants each, about fifteen seconds a sheet.

| sheet | tile | sheet | covers | mean / peak |
|---|---|---|---|---|
| `scatter_plants.png` | 128×128 | 512×256 | 1.0 m square | 0.591 / 0.727 |
| `scatter_rocks.png` | 256×128 | 1024×256 | 1.9 m wide | 0.639 / 0.729 |

### Variants, not rotation frames

The boulder sheet is one object turned through a full roll, because the
boulder rolls. Nothing in the scatter moves. What it needs instead is to not
all be the same plant, so each tile is a **different** object grown from its
own seed and the engine picks one per position. `terrain_view.gd` also
mirrors half of them, which makes eight read as sixteen for free — stone and
scrub have no handedness to give the trick away.

### The ground plane is the bottom edge of the tile

Both kinds sit on the hill, so the sprite has to meet the surface with no gap
and no overhang. Rather than cut a flat base into the mesh — boolean surgery
that breaks differently in every Blender version — **the camera frame starts
at z = 0**. Everything below the ground plane is simply outside the frame.

That one decision is why `_draw_scatter` can anchor the tile's bottom edge to
the surface point and turn it onto the surface normal, without knowing
anything about where the soil line falls inside the art. It is also why the
rocks read as half-buried: the camera cropped the buried half away.

### The scrub has no solid mass, deliberately

The bush went through three versions. The first two built it from displaced
icosphere lumps, and both read as a mossy boulder rather than a plant — once
with blades pushed through it to break the outline. The reason is structural:
a faceted low-poly mound **is** the silhouette of a stone, and the rock sheet
is rendered from the very same recipe. No amount of extra noise was going to
separate them.

So the scrub is thirty-odd short twigs splayed almost flat, with no solid
body at all. A ragged, see-through outline is something a rock cannot
accidentally produce. The mix is also fixed by index — variants 0–4 grass,
5–7 scrub — because rolling for it gave seven grass tufts out of eight, which
is just what an unweighted coin does to a sample that size.

### What the engine does with them

`terrain_view.gd` owns both. Plants go where the old line-drawn tufts went,
which is the zones that grow something. Rock goes on **all eight** zones at a
per-zone density: before this, the six zones from the cliffs upward — most of
the game — were a flat coloured slab with nothing on them at all.

The stone colour is the zone's own ground colour pulled most of the way
towards a neutral grey, derived rather than listed in `zones.json`, so the
hillside keeps looking like it is made of one material when a zone's palette
is tuned.

## Checks worth keeping

`pack_sheet.py` refuses to write a sheet whose frames differ in size, or that
has **no transparent pixels at all** — that means `film_transparent` was off,
and the result composites over the sky as a grid of black squares. That looks
like a game bug rather than an export mistake, so it is caught at the source.

It also prints, per frame, **which tile edges the art touches** and how much
of the tile it fills. Art that runs off its tile is clipped, and clipping is
near invisible once the sprite is twenty pixels tall in the game — it just
looks like the artist drew a flat-sided bush. The first plant render had
blades off the left and top edges and the first rock filled its tile corner
to corner; both were caught by this line and by nothing else. Touching the
**bottom** edge is correct for the scatter sheets, so this reports rather
than fails.

`validate` checks that each sheet's pixel size is what its tile size and
column count imply, that its frame count fits in its rows, and that its
brightness constants are a real measurement. This is the one way the pipeline
can break silently: nothing throws if a sheet is re-rendered at a different
tile size, the code just reads the wrong rectangle and draws a quarter of one
rock and three quarters of its neighbour.

## The fallback

`_draw()` keeps the original flat drawing and uses it if the texture is
missing. The sheet is a build artefact; losing it should cost the look of the
rock, not the game.

## Not done

Only the boulder is a rendered asset. These are still drawn in code:

- **The climber** — a two-bone IK figure in `climber.gd`. Rendering him would
  mean a sprite per pose, or baking the IK into an animation, which is a
  much larger job than a rotating rock.
- **The hill, mountains and clouds** — flat polygons in `terrain_view.gd` and
  `sky_view.gd`. They are generated from the slope's geometry and would have
  to stay procedural, so any Blender contribution would be tiling textures
  rather than sprites.
- **Snow, ice and mud patches** — the hazard fields in `hazard_field.gd` are
  still flat shapes. These would suit a sheet better than the hill does,
  since each patch is a discrete object sitting on the surface, which is
  exactly what the scatter pipeline already handles.
- **Trees** — the Forest zone grows scrub and nothing taller. A tree is a
  bigger ask than a bush: it needs to sit behind the boulder rather than on
  the same layer, which means a draw order the terrain view does not have.
