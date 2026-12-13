# Custom assets, made in Blender

Everything that stands on or behind the hill is a Blender render. The boulder is modelled and rendered in Blender rather than drawn with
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

Two scales of displacement, both slight: it is round to within about 6%. The
first one was beaten up so hard, to make the turning readable from its outline,
that it looked like a potato. Darker and paler facets show the turning now
(`_add_markings`).

It also **rolled backwards** until 2.1. Blender's +Y rotation is clockwise from
this camera and the script used the negative under a comment saying it was
clockwise. `validate` measures the direction, and the roundness, off the sheet.

## The brightness constants, which are not optional

The sheet is rendered **neutral grey** so that one sheet serves every boulder
type: `BoulderCatalog` gives each a body colour and the engine tints with it.

Tinting multiplies. Granite's body colour is about 0.46, the render's mean is
0.532, and the first version therefore drew the rock at 0.26 — a black hole
where a stone should be. `boulder_2d.gd` divides that grey back out:

| constant | value | what it is |
|---|---|---|
| `SHEET_MEAN` | 0.532 | mean brightness of the sheet's opaque pixels |
| `SHEET_PEAK` | 0.773 | brightest opaque pixel |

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

## The climber: a stickman, animated

```
blender --background --python tools/blender/make_climber.py -- <dir>
python tools/blender/pack_sheet.py <dir> assets/sprites/climber_cycles.png 8
```

48 frames: three 16-frame cycles at 256×256, packed 8 × 6 into 2048×1536.
About 15 seconds.

| cycle | what it is | clock |
|---|---|---|
| `push` | shoving, full lean, both hands on the rock | stride |
| `rest` | walking behind the rock, not driving it | stride |
| `stand` | the rock is gone; upright, idle sway | time |

`push` and `rest` run on the **stride** clock, which advances with distance
covered, so the legs never walk on the spot. `stand` runs on time, because an
idle that only animates while you are moving is not an idle.

`climber.gd` cross-fades between cycles over 0.18 s. The cycles are baked at
fixed leans, so switching outright snaps the whole body a hand's width in a
single frame; dissolving across two frames of a walk is invisible and the
snap is not.

### The pose maths is the game's own, ported

`climber.gd` already poses the figure — a lean that grows with effort, a
stride clock, breathing, and a two-bone IK solve for every elbow and knee.
Inventing a second animation in Blender would have given a figure that moved
differently from the one the game falls back on. So `pose()` in the script is
a port of `_draw_figure()`, constant for constant, and `solve_joint()` is a
port of `_solve_joint()`.

What the render adds is shape and weight: real tubes lit from the same upper
left as everything else, near limbs pulled toward the camera and far ones
pushed away so the body has depth, and three things flat polygons cannot
sell — a shoulder **surge** on the power stroke, a head bob at twice stride
frequency, and hands that stay planted while the body drives through them.

### He was pushing the boulder with his back

Worth writing down, because the wrong version looked fine until someone
asked the right question.

Two mistakes, in different files, compounding:

- `game_world.gd` aimed the hands at the point on the rock nearest his
  **feet**. The boulder is 2.7 m across and he is 1.78 m tall, so that point
  is low on the face and nearly underneath him.
- `Climber._local_hand_target` clamped reach from a **fixed anchor** 0.10 m
  ahead of the feet, while the arm was actually solved from the shoulder —
  which leaning carries out to about 0.52 m. The clamp therefore pulled the
  hands roughly half a metre short.

Together they put his hands at x ≈ 0.45 with his leading shoulder at x ≈
0.52: **the hands finished behind the shoulder.** He met the stone with his
chest and his arms hung underneath him. And `climber_back_off` had been
tuned down to 0.52 m to compensate, which jammed him against the rock and
made the whole thing look deliberate.

Fixed by aiming from the chest, clamping from the shoulder the arm really
hangs from, and standing him back at 1.0 m. The grip also sinks `GRIP_BITE`
= 0.14 m into the surface, because hands that stop exactly on it leave a
hairline of sky between fist and stone.

![The climber pushing](shots/climber-push.jpg)

### Then the hands were still wrong, twice more

Fixing the aim and the clamp got the arms pointing the right way. On a phone,
at the size the figure actually appears, two more faults were obvious:

**The far hand floated.** It was placed as the near hand plus a flat
`(-0.09, -0.11)` in free space. Because the rock's surface curves away, an
offset in free space moves a point OFF the sphere - so that hand hung in the
gap with nothing under it. Both hands are projected onto the rock now, aimed
from two different body heights (chest and waist), which is also what makes
them sit at two believable heights instead of one on top of the other.

**Resting, he reached for a rock he could not touch.** The `rest` cycle still
aimed at the stone, but with the lean mostly gone the shoulder sits far
enough back that the arms clamp about a quarter of a metre short - a figure
standing stiff-armed at thin air. He has let go when he is resting, so the
arms come down and swing with the stride.

### Every joint folded the wrong way

Elbows bent upward and knees bent backward, in the drawn figure and in the
port of it. The solver takes a sign for which way to fold and is equally happy
with either, so nothing failed. The signs are named now, `ELBOW_BEND` and
`KNEE_BEND`, and `validate` checks the direction each one produces.

### The drawn rock is not the sphere the maths uses

The last gap was not a bug in the pose at all. The hands were landing exactly
on the nominal 1.35 m sphere, and were still measurably clear of the stone:
**5 px, about 0.11 m**, counted off a screenshot. The drawn boulder is a
lumpy Blender render whose silhouette dips inside its nominal radius, and it
rolls, so which parts dip changes every frame.

So `GRIP_BITE` is 0.18 m - far more than "just enough to overlap" - and he
stands 0.85 m back rather than 1.0 m, because at 1.0 m his arms were already
at full stretch and could not have reached further however deep the bite.

Going deep is safe and going shallow is not, and the reason is draw order:
the climber is added after the boulder, so he draws **on top** of it. A hand
inside the stone is still drawn, and reads as pressed against it. A hand
outside it hangs in the sky.

`validate` checks both hands land between 0.08 m and 0.30 m inside the
nominal sphere. The window being entirely below zero looks wrong until you
know the paragraph above, which is why it is written next to the check.

### His hands are painted into the sheet

Every other sprite is placed by the engine at run time. His are not: the
Blender script worked out where the rock face would be, from the starter
boulder's radius and how far behind it he stands, and drew his hands there.
Move either number and his hands grip the air where the rock used to be,
with no error and nothing that looks like a bug rather than bad art.

`validate` checks both against the live values, and then checks the thing
that actually matters: that his hands land **on** the rock.

The first version of that check asked only whether the hands were forward of
the shoulder, and **passed with the bug reinstated** — a target far enough
out clamps to a straight forward arm whatever you measure from. Both halves
of the original bug were then reintroduced one at a time to confirm the
replacement fails on each.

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

## The fallbacks are weaker than they look

Every sheet has a `!= null` check and a drawn version behind it, and that is
worth less than it reads. The sheets are **preloads**, so deleting one from
the project is a parse error and the fallback never gets the chance to run.
What the check actually covers is a sheet that fails to load out of an
exported pack.

The drawn versions earn their place for a different reason: they are where
the geometry lives in a form that can be read and tested without rendering
anything. `make_climber.py` is a port of `climber.gd`, not the other way
round.

## The rest of the mountain

```
blender --background --python tools/blender/make_scenery.py -- <kind> <dir>
python tools/blender/pack_sheet.py <dir> assets/sprites/<kind>.png 4
```

| kind | used for | drawn by |
|---|---|---|
| `peaks` | two ranges on the horizon | `sky_view.gd` |
| `clouds` | two layers of cloud | `sky_view.gd` |
| `trees` | pines, thick in the Forest, strays either side | `terrain_view.gd` |
| `mud`, `ice` | the patches that slow the rock or lose it | `terrain_view.gd` |
| `crystal` | Stardust caches, 16 frames of one turn | `stardust_cache_2d.gd` |

Loose rolling rocks reuse the boulder's own sheet.

The gloves are a second render of the climber with everything but his hands
held out, laid over the first and tinted with the cosmetic:

```
blender --background --python tools/blender/make_climber.py -- <dir> 16 gloves
python tools/blender/pack_sheet.py <dir> assets/sprites/climber_gloves.png 8
```

Re-render one and you must re-render both, or the gloves leave the hands.

New sheets need `mipmaps/generate=true` in their `.import` file. They are drawn
as small as a tenth of their size and shimmer without it.

The ground itself is still polygons, because its shape is the simulation's.

## Helpers, camps and the summit

`make_props.py` is the one set rendered in colour, because a goat is the same
goat in every zone:

```
blender --background --python tools/blender/make_props.py -- walkers <dir>
blender --background --python tools/blender/make_props.py -- props <dir>
python tools/blender/pack_sheet.py <dir> assets/sprites/helpers.png 8
python tools/blender/pack_sheet.py <dir> assets/sprites/props.png 5
```

`make_props.py -- flora <dir>` (packed 4 wide into `flora.png`) is what grows
beside the way. Its ice crystals stand only at the ends of real ice.

`make_ground.py -- soil|rock <dir>` models the inside of the mountain: one
12 x 6 m picture that repeats both ways, saved grey as `ground_soil.png` and
`ground_rock.png`. `GROUND_LOOK` in `game_world.gd` says which zone gets which,
and what lies on top. `make_sky.py -- <dir>` renders `earth.png` and
`moon.png`. The sun, mist, foothills and sea of cloud are drawn by
`sky_view.gd`; the shadows by `cast_shadows.gd`.

`helper_crew.gd` draws the helpers, `landmarks.gd` the camps and the flag.

## The other four boulders

`make_special_boulders.py -- marble|gold|crystal|meteorite <dir>` renders the
same 32-frame roll as Granite's, in colour, packed into
`assets/sprites/boulder_<kind>.png`. `Boulder2D.kind` picks the sheet and loads
it when that boulder is first pushed. Anything round that is not the one in his
hands (loose rocks, the menu) is still Granite's grey sheet, tinted.
Afterwards run `pack_boulder_icons.py` for the shop's small pictures. `validate`
measures that each rolls the right way and is round to within 9%.

## What he wears

`make_hats.py -- <dir>` (packed 4 wide into `hats.png`, mipmaps on) is one
picture per hat. `outfit.gd` draws him everywhere he appears: it works out where
his head and neck are in each frame with the same sums as `pose()` in
`make_climber.py`, lays the hat on, and draws the cape itself so that it can
blow about. If the climber is ever re-posed, change `neck_at()` and `head_at()`
too; `validate` measures them against the sheet. A whole game pays about 220
Stardust and everything on the Looks page costs 365.

## Pictures in the shop

`make_icons.py -- <dir>` models one thing for each upgrade (`pack_sheet.py`, 8
wide, into `icons.png`). A new upgrade in `upgrades.json` needs a function
there and its id in `UpgradeIcons.ORDER`, in the same place; `validate` says so
if either is forgotten. `icons.png` and the boulder sheets are drawn much
smaller than they are, so they are imported with `mipmaps/generate=true`.

## Hero powers

`make_powers.py -- punch|dash|web|hammer|giant|beam <dir>` renders sixteen
pictures of him in costume (packed 4 wide into `assets/powers/<kind>.png`), and
`-- icons <dir>` the six buttons (packed 6 wide into `icons.png`, which needs
`mipmaps/generate=true`). The boulder is not in them: `power_cutscene.gd` draws
whichever one he is really pushing.
