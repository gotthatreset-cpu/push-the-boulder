# Stage 3 — Zones, Hazards, Streaming Terrain

Stage 1 built a 60-segment ramp: 116 m of mountain. The summit is at 4000 m, so
that was never going to do. Stage 3 replaces it with a mountain that generates
itself as you climb, in eight zones, each with its own look and its own way of
stopping you.

Verified against Godot **4.7.2.stable** headless: 168 validation checks, 66
playtest checks, and a clean 1800-frame run of the real game.

---

## 1. How to test it

Press **F5**. You start, as always, in the Meadow.

### What you can see immediately

The HUD's zone line now reads **`Meadow     47 m to Forest`** and counts down
as you climb. That one line is most of what makes a long climb legible.

### Getting to a zone you can't reach yet

An un-upgraded run peaks at 3.3 m, and the Forest starts at 50 m. Rather than
grind, open [`scripts/world/run_controller.gd`](../scripts/world/run_controller.gd)
and change one number:

```gdscript
@export var boulder_start_distance: float = 12.0
```

Distance along the path converts to height at roughly **0.24 m per metre**, so:

| Set it to | You start in |
|---|---|
| `250.0` | Forest (~60 m) |
| `700.0` | Rocky Cliffs (~170 m) |
| `1500.0` | Snowline (~380 m) |
| `3000.0` | Glacier (~760 m) |
| `5200.0` | Storm Peaks (~1300 m) |
| `8200.0` | Above the Clouds (~2000 m) |
| `12000.0` | Space Ascent (~2900 m) |

It's an `@export`, so you can also just change it in the inspector on the
`RunController` node without touching the file. This is the same mechanism
Stage 4's checkpoint camps will use.

### What to look for in each zone

| Zone | Starts | Look | Hazards |
|---|---|---|---|
| **Meadow** | 0 m | Green, warm, blue sky | none — it's the tutorial |
| **Forest** | 50 m | Dark green, dim, close fog | mud |
| **Rocky Cliffs** | 150 m | Grey-brown, bright, steeper | rolling rocks, some mud, first wind |
| **Snowline** | 350 m | White, thin, cold light | ice, rolling rocks, wind |
| **Glacier** | 700 m | Blue-white, glossy, vast | heavy ice, wind |
| **Storm Peaks** | 1200 m | Near-dark, steepest | **lightning**, strong wind, rocks, ice |
| **Above the Clouds** | 1900 m | Bright, almost no fog, fierce sun | strong wind, slight low gravity |
| **Space Ascent** | 2800 m | Black sky, no fog at all | **0.45 gravity**, meteorites |

Things worth watching for specifically:

- **Zone seams.** Zones blend over the last **30 m** below a boundary. Fog, sky,
  sun colour and colour grading all cross-fade; the ground colour changes per
  terrain chunk, so it steps rather than fades. Watch for the fog to thicken as
  you approach the Forest.
- **Lightning in Storm Peaks.** Flash first, then a beat, *then* the crack —
  because that's how distance works, and the gap is what makes you flinch.
  About a third of strikes are close enough to take your grip.
- **Wind gusts** are sideways, not head-on. A headwind would just be a steeper
  slope; a crosswind makes you steer.
- **Ice vs mud.** Mud takes 30% of your push and makes the rock sticky. Ice
  leaves your push alone and takes the *rock's* friction, plus it makes your
  own grip 2.6× more likely to fail. They are genuinely different problems.
- **Space.** Gravity at 0.45 cuts both ways: the rock is easy to start and
  horrible to stop.

### A thing you probably won't see yet

Hazards are placed about one per 50–70 m of path. An un-upgraded run covers
about **13 m** of path, so you can start a run in the Glacier and never touch
ice. That's intended — hazards become the real obstacle once upgrades let you
cover ground. The high-altitude playtest confirms they fire; it just takes a
longer climb than a fresh save can manage.

---

## 2. How the mountain works now

### Frames are cached forever, chunks are not

The two halves of "terrain" have wildly different costs, so they're handled
differently:

**Frames** — where the surface is — are computed once and kept. Each is one
`Transform3D`; 2000 segments is about 128 KB. Each depends on the one before
it, so discarding them would mean re-integrating the whole path from the bottom
to answer any question about it.

**Chunks** — collision shapes and meshes — are built and freed constantly. A
chunk is 8 segments (64 m of path): one `StaticBody3D` holding 8 deck shapes
and 16 rail shapes, plus two `MultiMesh` instances. Only a window of
**2 behind + 4 ahead** exists at any moment, so the loaded set never exceeds
**7 chunks** however far you climb. There's a test for that bound.

### It's deterministic

Segment N always has the same incline and the same hazards, in every run, every
time. Both come from N and the world seed rather than from a rolling RNG. A
player who loses the rock and tries again has to be able to *learn* the
mountain; anything else makes it unfair rather than hard.

### Materials are cached per zone, not per chunk

Each ground material owns a 512×512 `NoiseTexture2D`. The mountain streams in a
new chunk every few seconds, so building a material per chunk would generate
hundreds of identical noise textures and stutter the game. There are only ever
eight — one per zone — shared by every chunk in it. See
[`terrain_materials.gd`](../scripts/world/terrain_materials.gd).

### Zones are data, logic, and presentation — kept apart

| File | Owns | Needs a renderer? |
|---|---|---|
| [`data/zones.json`](../data/zones.json) | The eight zones | — |
| [`autoload/zone_manager.gd`](../autoload/zone_manager.gd) | Which zone, blending, modifiers | No |
| [`zone_visuals.gd`](../scripts/world/zone_visuals.gd) | Fog, sky, sun, grading | Yes |
| [`zone_hazards.gd`](../scripts/world/zone_hazards.gd) | Wind, lightning, gravity | No |

ZoneManager owns no scene nodes, which is why all eight zones can be tested for
correctness headlessly. Adding a ninth zone needs no code at all.

---

## 3. Three bugs worth describing

### The off-by-one that cost three quarters of the climb

The playtest reported the first run's peak falling from **3.30 m to 0.85 m**.
Nothing in the import or the 168 structural checks noticed.

The cause: `_frames[i]` held the basis of segment `i-1`, while `_frames[i+1]`'s
origin had been computed from segment `i`'s basis. So every deck pointed one
direction and ended up somewhere else — a small **step at every single segment
boundary**, which a 900 kg sphere bumps into all the way up.

The invariant is now written out in the code, and tested directly:

```
consecutive path segments meet exactly (worst gap 0.000000 m)
```

That check would have caught it instantly, which is why it exists now.

### Two floating "+Grit" numbers for one payout

A Stage 2 regression this stage exposed. `RunController._on_run_ended` emitted
`grit_awarded` for the run payout — correct in Stage 1, but Stage 2 moved the
economy into `GameState`, which now emits it too. The HUD was spawning two
floaters for the same Grit. `GameState` owns it; `RunController` no longer
emits, and `end_run()` takes the boulder's position so the number still floats
off the rock.

### Zones would have broken Stage 4 before it was written

Zones keyed off `GameState.current_height`, which is height **since this run
began** — the right number for the economy and the rollback rule. But
`reset_to()` zeroes it, so a Stage 4 checkpoint camp at 800 m would have started
you in the Glacier and shown you the *Meadow*.

There's now an explicit distinction: `current_height` for the economy,
`GameState.altitude()` for zones, with `run_start_altitude` taken from the
path's own geometry. The high-altitude playtest exercises exactly this, and
it's the mechanism checkpoints will use.

---

## 4. Testing commands

```powershell
godot --headless --path . res://scenes/test/validate.tscn
```

**168 checks** (was 124). New in Stage 3: the eight zones and their boundaries,
blend behaviour, gravity/incline interpolation, that all six hazards appear
somewhere, path geometry continuity and monotonicity, `segment_at_height`
agreement, chunk load/free/reload and the bound on the loaded set, hazard
determinism across two builds of the same chunk, and that `ZoneVisuals` works
on a *copy* of the environment rather than writing zone colours into
`default_env.tres` on disk.

```powershell
godot --headless --path . res://scenes/test/playtest.tscn
```

**66 checks** (was 32). New: the ground is never missing under the boulder
during a real run, zone transitions announce themselves correctly, mud and ice
effects with overlap priority and fallback, that a reset never inherits a
surface, rolling rocks staying frozen until triggered, low gravity reaching the
physics body, and a full run starting at **1500 m along the path** with real
Snowline terrain, live hazards and streaming running together.

Both suites still print one `ERROR: Parse JSON failed` and two warnings — the
deliberately-corrupted saves from the Stage 2 backup-recovery test. The
`--- N checks, 0 failed ---` line is what matters.

### Measured, unchanged from Stage 2

The streaming mountain reproduces the fixed ramp's feel exactly, which is the
result you want from a rewrite like this:

```
climb rate     0.095 m/s from a standstill  (identical)
first run      3.30 m -> 3 Grit             (identical)
after 18 lvls  0.258 m/s                    (identical)
first upgrade  1m 28s                       (identical)
```

---

## 5. Known Stage 3 gaps

- **No trees, grass, rocks or props.** Zones differ by colour, light, fog and
  hazards, not by scenery. The grass and tree shaders, drifting clouds, birds
  and the day/night cycle are Stage 6. Right now the Forest is a dark green
  path, not a forest.
- **No music.** `mood` is in the zone data (`calm`, `hushed`, `exposed`,
  `thin`, `vast`, `violent`, `serene`, `weightless`) waiting for Stage 6's
  crossfades.
- **No checkpoint camps**, so the upper zones are only reachable by editing
  `boulder_start_distance`. Stage 4.
- **No helpers, prestige or boulder types.** Stage 4.
- **The player's own footing ignores ice.** Ice raises your grip-failure
  chance and takes the rock's friction, but you don't personally slide. Stage 6
  polish.
- **Lightning doesn't light anything.** It's a screen flash, a shake and a
  slip; there's no actual bolt in the sky. Stage 6.
- **Still unverified by eye.** Headless has no renderer. Zone colours, fog
  densities and the blend have been tested for *correctness* — that space has
  no fog, that the sun is fiercer above the clouds, that the shared environment
  resource isn't mutated — but nobody has looked at them. Expect the fog
  densities in particular to want tuning.

---

## 6. Files

### New

```
data/zones.json                      The eight zones. Pure data.
autoload/zone_manager.gd             Which zone, blending, physics modifiers.
scripts/world/mountain.gd            Streaming procedural path.
scripts/world/terrain_materials.gd   Per-zone materials, cached.
scripts/world/zone_visuals.gd        Fog, sky, sun, colour grading.
scripts/world/zone_hazards.gd        Wind gusts, lightning, low gravity.
scripts/hazards/hazard_patch.gd      Mud and ice.
scripts/hazards/rolling_rock.gd      Loose rocks and meteorites.
docs/STAGE3.md                       This file.
```

### Removed

```
scripts/world/slope_builder.gd       Replaced by mountain.gd. Its 60-segment
                                     fixed ramp could not reach 4000 m, and
                                     keeping two path generators around would
                                     have been worse than deleting one.
```

### Changed

```
project.godot                        ZoneManager autoload (before UpgradeManager).
autoload/game_state.gd              altitude() / run_start_altitude; end_run
                                    takes a world position.
scripts/world/run_controller.gd     Mountain instead of SlopeBuilder; sets the
                                    run's start altitude; no longer double-emits
                                    grit_awarded.
scripts/boulder/boulder.gd          Surface counting (mud/ice), gravity from the
                                    zone, reports its position with the height.
scripts/player/player.gd            Push scaled by surface; ice raises slip
                                    chance.
scripts/ui/hud.gd                   Zone line with distance to the next zone.
scenes/world/world_test.tscn        Mountain, ZoneVisuals, ZoneHazards.
scenes/boulder/boulder.tscn         Collision mask 1 -> 9 (world + hazard), so
                                    rolling rocks can actually hit the boulder.
scenes/player/player.tscn           Collision mask 5 -> 13 (+ hazard).
tools/validate.gd                   124 -> 168 checks.
tools/playtest.gd                   32 -> 66 checks.
```

The UTF-8 BOM warning from Stage 1 still applies to `.tscn` and `.tres` files;
the BOM audit covers all 40 text files and they're clean.
