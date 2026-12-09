# Stage 6 — Audio, Settings, Menus, Polish, Export

The last stage. Audio, a main menu, a pause menu, a full settings screen with
key rebinding, the F9 debug overlay, grass and trees and clouds and birds and a
day/night cycle — and the export preset that turns all of it into an `.exe`.

Verified against Godot **4.7.2.stable** headless: **448 validation checks**,
**144 playtest checks**, a clean boot of the main menu and a clean 900-frame
run of the world — plus the exported `.exe`, run and verified.

---

## 1. How to test it

**F5 now opens the main menu**, not the game. That's the real entry point.

| Try this | Expect |
|---|---|
| Launch | A title screen with a slowly shifting background and a drone. |
| **Push the boulder** | The game, with wind, breathing and a rumble when the rock moves. |
| **Esc** mid-climb | The pause menu, showing where you are and what you have. |
| **Esc → Settings** | Display, Camera, Audio, Gameplay and Controls, all live. |
| Drag the **FOV** slider | The view changes under the cursor, before you let go. |
| Click a **control**, press a key | Rebound. Try binding one that's taken — it refuses and says who has it. |
| **F9** | The debug overlay. **F10** cycles 1x → 2x → 4x → 8x → 0.25x. |
| **Tab** | The shop, as before. Esc backs out of it, not into the pause menu. |

### Listen for

- **Footsteps change with the ground.** Grass in the Meadow, dirt in the
  Forest, snow on the Snowline, and ice the moment the rock is on an ice patch
   — surface beats zone.
- **Breathing speeds up as you tire**, from about one breath every four
  seconds at rest to one a second when spent, and grunts start below 55%.
- **The rumble pitches up with the rock's speed**, so a runaway boulder is
  unmistakable without looking at it.
- **Zone music crossfades over 3.5 seconds.** Eight drones, one per mood. The
  tritone in Storm Peaks is deliberate.
- **Space is silent.** No atmosphere, no wind bed — a better way to say "you
  are in space" than any amount of extra noise.

### Look for

- **Grass sways out of phase with itself.** Two waves — a slow roll and a
  faster flutter — computed from world position in the vertex shader, so ten
  thousand blades animate for nothing.
- **Clouds go below you at about 1900 m**, which is the point of that zone's
  name, and fade out entirely by 3000 m.
- **Birds circle** below 1600 m and disappear above it.
- **The sun moves.** Twenty real minutes per day.

---

## 2. Audio, and the thing you should know about it

**There are no .wav files. Every sound is synthesised in code at boot.**

The brief asks for CC0 audio from Kenney and freesound, and section 3 below
names the exact packs and filenames. But a game that won't make a noise until
you've downloaded a hundred megabytes of someone else's zip isn't finished, so
[`sound_bank.gd`](../scripts/audio/sound_bank.gd) generates all 23 effects and
8 music beds from noise and sine waves in **1.9 seconds** at startup.

Being straight about it: **this is placeholder audio.** The footsteps are
filtered noise bursts; the music is slow drones. It is nowhere near a recorded
library. But it is *real audio* — it ducks, it crossfades, it tracks the
boulder's speed, and every mix decision in `AudioManager` is audible and
tunable right now instead of after a download.

Technically it's 16-bit mono PCM in `AudioStreamWAV`, the only stream type
Godot takes a raw buffer for without an import step. Looping sounds use
overlap-add — the tail is mixed into the head on a ramp and then discarded —
because a hard loop point in noise clicks once per cycle, which is far more
noticeable than the sound itself.

### The mix

| Bus | Carries |
|---|---|
| Master | everything |
| Music | one drone, crossfaded on a zone change |
| SFX | a pool of 16 reused players, plus the boulder rumble |
| Ambience | one wind bed, volume and pitch from the zone |

Sixteen reused players rather than one node per sound: footsteps, impacts and
chimes overlap constantly and allocating a node several times a second forever
is not a thing to do. When all sixteen are busy the **quietest** is stolen —
inaudible, and it never drops a chime for a footstep.

---

## 3. Replacing the audio with CC0 recordings

Everything below is CC0 (public domain). **Nothing needs code changes** — drop
the files in and add one line per sound to `AudioManager`.

### Where to get it

| Pack | Where | What to take |
|---|---|---|
| **Kenney — Impact Sounds** | kenney.nl/assets/impact-sounds | `impactSoft_heavy_000..004`, `impactMining_000..004` |
| **Kenney — RPG Audio** | kenney.nl/assets/rpg-audio | `footstep00..09`, `handleSmallLeather`, `cloth1..3` |
| **Kenney — UI Audio** | kenney.nl/assets/ui-audio | `click1..5`, `switch2`, `confirmation_001` |
| **Kenney — Interface Sounds** | kenney.nl/assets/interface-sounds | `confirmation_001..004`, `question_001` |

For wind, thunder, breathing and music, search **freesound.org** and filter
the licence facet to **Creative Commons 0**:

| Sound | Search for |
|---|---|
| `wind_light` / `wind_heavy` | "wind loop", "mountain wind ambience" |
| `rumble` | "stone rolling", "boulder low rumble loop" |
| `thunder` | "thunder distant", "thunder crack" |
| `breath_in` / `breath_out` | "breathing exhausted", "heavy breathing" |
| `grunt_light` / `grunt_hard` | "effort grunt", "lifting grunt" |
| music, 8 moods | "ambient drone loop", "cold pad", "dark drone" |

### Where to put it

```
assets/audio/sfx/     wind_light.ogg, rumble.ogg, step_dirt.ogg, ...
assets/audio/music/   music_calm.ogg, music_hushed.ogg, ...
```

Use the sound ids from `SoundBank.known_ids()` as the filenames and the whole
thing is one function. In `AudioManager`, replace the `SoundBank.get_sound(id)`
calls with:

```gdscript
func _stream_for(id: String) -> AudioStream:
	for folder: String in ["sfx", "music"]:
		var path := "res://assets/audio/%s/%s.ogg" % [folder, id]
		if ResourceLoader.exists(path):
			return load(path)
	return SoundBank.get_sound(id)  # fall back to the synthesised one
```

That way a partial replacement works: any sound you haven't recorded yet keeps
its generated version. Set looping on the imported `.ogg` files in the Import
tab (Loop: on) for `wind_*`, `rumble` and every `music_*`.

---

## 4. Settings

Everything the brief lists, all live, all saved immediately:

**Display** — fullscreen, four resolutions, V-Sync, three quality presets
**Camera** — FOV 60–110, mouse sensitivity, head bob, invert look
**Audio** — four volume sliders, reading the buses themselves so the slider
can't disagree with what you're hearing
**Gameplay** — floating numbers, automatic restart
**Controls** — all ten actions rebindable

### Two decisions worth stating

**Settings live in `user://settings.json`, not in the save.** They're about
this machine, not this playthrough: deleting your save to start again
shouldn't reset your resolution, and a save copied to another computer
shouldn't drag a 4K fullscreen setting onto a laptop.

**Only keyboard and mouse bindings are rebindable; gamepad bindings are left
alone.** Someone rebinding "push" to F does not want their controller to stop
working. There's a test for it.

Rebinding refuses a key another action already owns and says which one has it,
rather than silently stealing it and leaving you unable to walk forward. Escape
cancels a capture instead of binding Escape — otherwise the first thing anyone
does is lose the pause menu.

Defaults are captured from the InputMap at boot *before* anything can override
them, so "reset to defaults" is exact rather than a second hard-coded table
that can drift.

---

## 5. The F9 overlay

The three readouts the brief asks for — **income per second**, **time to the
next upgrade**, **a speed multiplier** — plus performance, climb and push
diagnostics.

It computes nothing of its own. Every number comes from a function that already
existed for the game's own use (`GameState.grit_per_second()`,
`seconds_to_afford()`, `Player.get_push_debug()`), so the overlay cannot
disagree with the game.

**F10** cycles the time scale, which is what makes an incremental testable at
all — checking a two-hour pacing target in real time is not a thing anyone will
do twice. It resets to 1x when the overlay closes, so nobody spends a session
wondering why the game is fast.

---

## 6. Four bugs

### A parse error in the test suite became a hang, not a failure

The validate suite stopped exiting. No output, no error, 140 seconds of CPU.
The cause was a one-line type-inference error — `var text := overlay._compose()`
where `overlay` is an untyped `Node` — which meant `validate.gd` **failed to
load at all**. The scene booted with no script attached, so nothing ever called
`quit()`, and it sat there forever.

Two things came out of that. First: `validate.gd` now writes each step to
`user://validate_progress.txt`, opened and closed per line, because stdout is
buffered when piped and a hang produces an empty log. Second: **always read
stderr.** The parse error was sitting in stderr the whole time, unbuffered, and
the moment I captured it separately the cause was obvious.

### Two test bugs that each reported the opposite of the truth

The head-bob test measured the camera's **global** travel, which is dominated
by the player walking up the slope — so it concluded that turning head bob
*off* made the camera move *more* (0.228 m against 0.168 m). The rig puts bob
on the camera's **local** offset. Measured there, the result is unambiguous:
**0.1020 m with bob, exactly 0.0000 m without.**

The FOV test asserted `camera.fov == 80.0`, failed, and printed `(80)`.
`camera.fov` is a live composite — the rig lerps it toward `base_fov` plus the
low-stamina tunnel-vision pinch, and the push earlier in the test had drained
the bar, so the camera was legitimately at about 79.6. My own `%.0f` rounded
that to a deceptive "80" and hid the entire cause. It checks `rig.base_fov`
now, and prints two decimals.

### A parse error in weather.gd made six checks vanish rather than fail

The same shape as the hang above, but quieter. `var scale := [0.0, 0.5, 1.0][i]`
cannot infer a type — indexing an untyped Array literal yields a Variant — so
`weather.gd` failed to parse, `Weather.new()` returned nothing, and the six
checks that needed a Weather node **simply did not run**. The suite reported
"442 checks, 1 failed" and looked almost fine.

The data-only weather checks passed, which is what made it convincing. The tell
was `Nonexistent function 'new' in base 'GDScript'` on stderr — which I only
saw because of the lesson from the hang.

### Two writers were fighting over the sun

`SkyRig` scaled the sun's energy for day and night; `ZoneVisuals` set it per
zone. Both every frame. SkyRig's version multiplied *its own previous result*,
so whenever it happened to run second the sun faded to black in a few seconds.

Now SkyRig owns the sun's **direction** and publishes `daylight()`;
ZoneVisuals owns its **colour and brightness** and multiplies by that. One
writer each.

### `monitoring` can't be set inside `body_entered`

Carried over from Stage 5 and worth repeating here because it's the same shape
as the hex-literal bugs below: the test suite passed, and the only sign was an
`ERROR:` line in a log nobody was reading.

### Invalid hex literals, and headless keyboards

Two seeds were written as `0x571ND` and `0xB1RD5` — I was spelling words in
hex, and `N` and `R` aren't hex digits. And `DisplayServer.keyboard_get_keycode_from_physical()`
isn't supported headless, so listing the key bindings logged an error per
action; it's now guarded and falls back to the raw keycode name.

Also fixed: a multi-line lambda can't be a non-final argument in GDScript — the
dedent before the comma is a syntax error — so the settings sliders hoist their
setters into locals.

---

## 6b. Weather, pebbles and crack decals

Three items from the brief that were missing when Stage 6 was first written,
added afterwards.

### Weather

Per-zone, declared in `zones.json` as a `kind` and an `intensity`:

| Zone | Weather |
|---|---|
| Meadow | clear — the first thing a player sees should not be weather |
| Forest | rain, 0.30 |
| Rocky Cliffs | clear |
| Snowline | snow, 0.50 |
| Glacier | snow, 0.35 |
| **Storm Peaks** | **snow, 1.00** — driving |
| Above the Clouds | clear — being above the weather is the point of the name |
| Space Ascent | clear |

**It is purely visual.** The zone already has wind, ice and lightning working
against you; a fourth penalty on the same slope would be piling on. There's a
test asserting a weather block carries nothing but `kind` and `intensity`, so
it can't quietly grow a stat.

One tall emission box per kind, parked above the player and moved with them, so
you are always inside weather with one emitter and no bookkeeping. Both are
`top_level` — without that the player's rotation swings the snow around them
and the world appears to spin. Zone changes ramp `amount_ratio` rather than
restarting the emitter, because restarting makes every flake vanish and
reappear at once.

### Pebbles

A second emitter on the boulder, separate from the dust because they are a
different thing: 14 instead of 48, solid lit spheres instead of quads, real
gravity (**-11.0 against the dust's -1.1**) so they arc and land, and a lot of
tumble. They start at **1.8 m/s** where dust starts at 0.6 — a slow roll
raises dust but does not throw stones — and they stop on mud, which has
nothing loose on it.

### Crack decals

`EventBus.boulder_impact` above 5 m/s projects a crack onto the path, sized and
darkened by how hard the landing was (1.10 m at the gentlest, 2.60 m at the
worst). They hold, then fade over 7 seconds, so a bad run leaves a trail of
evidence rather than permanently redecorating the mountain.

A **fixed pool of 12**, reused oldest-first: a decal is a projection the
renderer resolves against everything in its box, so twenty impacts allocate
nothing and the cost is capped however badly the run goes.

The crack texture is **drawn in code** — 6 to 9 branches radiating from the
centre, each a random walk that thins toward the tip, with occasional forks.
Noise would give a smear; what makes it read as stone is that the lines are
thin, connected and all come from one place. The test checks that: it must
cover **less than 35%** of the texture (it covers 1.4%).

---

## 7. The .exe — built and verified

**The build exists** at `build/windows/`:

```
PushTheBoulder.exe   104.07 MB
PushTheBoulder.pck     0.33 MB
```

Ship **both files together, in the same folder**. The `.exe` carries the
engine; the `.pck` carries the game.

The export templates (1222 MB) are installed at
`%APPDATA%\Godot\export_templates\4.7.2.stable\`, so re-exporting from here on
is one command:

```powershell
godot --headless --path . --export-release "Windows Desktop" build/windows/PushTheBoulder.exe
```

Or **Project → Export… → Export Project…** in the editor; the "Windows Desktop"
preset is already configured, with `tools/`, `docs/` and `scenes/test/`
excluded. **110 files** are packed and none of the test tooling is among them.

### What was verified about the build

- The exported game **boots clean** — 600 frames of the main menu, exit 0, no
  Godot errors or warnings. That exercises all twelve autoloads, the sound
  synthesis, all five JSON data files and the settings panel.
- **Gameplay runs clean in a release build** — 900 frames, exit 0. Release
  builds refuse a scene path on the command line, so this was done by
  temporarily pointing `run/main_scene` at the world, exporting a throwaway
  probe binary, running it, and then restoring the menu and rebuilding.
- File metadata is set: product "Push the Boulder", with the description from
  `project.godot`.

### If you want a single file

Set `binary_format/embed_pck=true` in `export_presets.cfg` and you get one
larger `.exe` with no `.pck` beside it. Slightly slower to start; much easier
to send to someone.

### If you want a single file

Set `binary_format/embed_pck=true` in `export_presets.cfg` and you get one
larger `.exe` with no `.pck` beside it. Slightly slower to start; much easier
to send to someone.

The exported game writes its save and settings to
`%APPDATA%\Godot\app_userdata\Push the Boulder\` — the same place the editor
build uses, so your progress carries straight over.

---

## 8. Testing commands

```powershell
godot --headless --path . res://scenes/test/validate.tscn
```

**448 checks** (was 309). New in Stage 6: every sound synthesising to real
non-silent PCM at the right format; the ambient beds and all eight zone drones
marked as loops and genuinely distinct from each other; the four audio buses
existing with volume round-tripping and muting at zero; every bindable action
existing with a readable default; settings saving, loading, and clamping absurd
values; rebinding, conflict refusal, gamepad bindings surviving, and reset;
the settings panel, main menu and pause menu all building their controls; the
pause menu pausing, unpausing and refusing to open over the shop; the overlay
composing its readout with all three brief-mandated lines and resetting the
time scale on close; every zone having a scenery recipe, grass and trees
building, a decorated chunk producing a handful of MultiMeshes rather than
thousands of nodes, grass casting no shadows; the daylight curve staying in
range across a whole day; every zone declaring weather that carries no stats,
with the right zones getting snow and rain and the emitters keeping their own
transform; pebbles being fewer, heavier and later than the dust and drawn as
solids; and the decal pool being a fixed 12 with a code-drawn texture that is
thin lines rather than a smudge, sized by severity, capped under twenty
impacts, and gone after 7 seconds. Plus the export preset naming a Windows
`.exe`.

```powershell
godot --headless --path . res://scenes/test/playtest.tscn
```

New: the rumble getting louder and higher-pitched as the boulder speeds up;
footsteps picking the surface and ice overriding the zone; forty sounds
allocating no new players; the FOV and sensitivity sliders reaching the camera
mid-run; head bob measurably steadying the camera when turned off; and the
pause menu actually stopping the boulder.

Both suites still print one `ERROR: Parse JSON failed` and two warnings — the
deliberately-corrupted saves from the Stage 2 backup-recovery test.

If a suite ever hangs instead of failing, read
`%APPDATA%\Godot\app_userdata\Push the Boulder\validate_progress.txt` and the
process's **stderr**. That is how the hang above was found.

---

## 9. What is still not done

Being honest at the end rather than claiming otherwise:

- **The audio is synthesised placeholder.** Section 3 is the replacement guide.
  It is the first thing I would change.
- **Nothing has been verified by eye, in six stages.** Headless has no
  renderer. Every one of the 408 checks is logic, physics, structure or
  arithmetic. The arms, the eight zones' colours, the grass, the clouds, the
  menus, the toasts and the five boulder materials have all been tested for
  *correctness* and never once *looked at*. Expect to spend real time tuning
  what you see, particularly the helper poses, the fog densities and the grass
  density.
- **No controller has been tested.** The gamepad bindings are in the input map
  and the code reads the right axes, but no pad has been plugged in.
- **No lightning bolt in the sky.** Lightning is a flash, a shake, a slip and
  a thunderclap; nothing is drawn.
- **Volumetric fog is switched on at High quality** but its per-zone density
  has never been seen, so it may well be far too thick.
- **A cosmetic warning at exit.** Quitting prints
  `N ObjectDB instances were leaked at exit` — two `AudioStreamWAV`s and their
  playbacks, held by `SoundBank`'s static cache and the AudioServer. I tried to
  clear them on shutdown and it did not silence the warning, so it is left
  documented rather than half-fixed. It happens only as the process ends, the
  OS reclaims everything, and it has no effect on a running game.

---

## 10. Files

### New

```
scripts/audio/sound_bank.gd      23 effects + 8 drones, synthesised.
autoload/audio_manager.gd        Buses, pool, zone music, the live mix.
autoload/settings.gd             Every option, persisted; key rebinding.
scripts/ui/settings_panel.gd     The options UI, shared by both menus.
scripts/ui/main_menu.gd          The entry point.
scripts/ui/pause_menu.gd         Esc.
scripts/ui/debug_overlay.gd      F9, and F10 for time scale.
scripts/world/scenery.gd         Grass, trees and loose rock per zone.
scripts/world/sky_rig.gd         Clouds, birds, day/night.
scripts/world/weather.gd         Per-zone snow and rain.
scripts/world/impact_decals.gd   Crack marks, with a code-drawn texture.
resources/shaders/sway.gdshader  Vertex-shader wind.
scenes/ui/main_menu.tscn
scenes/ui/pause_menu.tscn
scenes/ui/debug_overlay.tscn
export_presets.cfg               Windows Desktop -> .exe.
docs/STAGE6.md                   This file.
```

### Changed

```
project.godot                  AudioManager and Settings autoloads;
                               main scene is now the main menu.
scripts/player/camera_rig.gd   FOV, sensitivity, invert and head bob from
                               Settings.
scripts/player/player.gd       No longer steals Esc from the pause menu.
scripts/world/mountain.gd      Calls Scenery.decorate per chunk; joins the
                               "mountain" group for the overlay.
scripts/world/zone_visuals.gd  Sole writer of the sun; applies day/night.
scripts/boulder/boulder.gd     Dust colour from the equipped trail cosmetic -
                               the Stage 5 loose end, now wired.
scripts/ui/shop.gd             Joins the "shop" group so the pause menu can
                               open it.
scenes/world/world_test.tscn   Scenery, SkyRig, PauseMenu, DebugOverlay.
tools/validate.gd              309 -> 408 checks, plus progress logging.
tools/playtest.gd              Stage 6 tests; scenery off for speed.
```

## Quality pass 2 - custom hands

The first quality pass fixed where the arms *were*. This one fixed what they
*are*.

### The hand is now a custom mesh

The palm was a `BoxMesh`: a brick, the same width at the wrist as at the
knuckles, with square corners and a flat back. It is now built vertex by
vertex in `ArmRigBuilder._palm()` - four rings along the hand through an
eight-point rounded profile, narrow and thin at the wrist, wider and thicker
at the knuckles, domed across the back and flatter on the palm side, with the
knuckle line swept back toward the little finger.

Fingers went from two bones to **three**, as a real finger has, each tapering
along its length, with a knuckle sphere at every joint and a rounded cap at
the tip so fingers no longer end in a flat disc. Each finger has its own
length and girth - middle longest, little shortest, thumb thickest - because a
hand whose fingers are all the same reads as a glove.

The thumb now comes off the *side* of the palm, lower and further back, and
points across the hand rather than along it. That single detail is most of
what separates a hand from a paddle with prongs.

The rig went from **14 meshes to 70**.

### Limbs taper

An arm is not a tube. `_limb()` replaced `_capsule()` and takes two radii: the
upper arm is thick at the shoulder and narrows to the elbow, the forearm does
the opposite. A sphere at the elbow and the wrist means the two tapers meet in
a joint rather than a visible step.

### Skin looks like skin

Subsurface scattering, so light passes through the thin parts - the edges of
fingers, the web of the thumb. This is most of what separates skin from
painted plastic, and at the distance the hands sit from the camera it is very
visible. Plus a finer, less saturated albedo, a warm tinted rim so the arms
read against dark rock, and a fine triplanar grain.

### Materials are applied by walking the tree

`ViewmodelArms.apply_gear()` named each mesh by path. When the hand gained
knuckles, fingertips and a third bone per finger, those new meshes would have
kept whatever material they were built with - a glove would have left half the
hand bare. It now walks every `MeshInstance3D` under the arm and gloves
whatever is under the wrist, so it cannot fall out of step with the geometry.

### The poses were re-solved, and the solver caught a mistake

Moving the shoulder invalidates every pose angle. The first re-solve put the
shoulder at `(0.28, -0.50, 0.16)` - far enough back that `contact_hard` needed
**0.614 m of reach from a 0.57 m arm**, and the solver silently clamped four
poses to a nearly-straight elbow. The shoulder moved to `(0.26, -0.38, 0.14)`
and all ten poses now solve with a genuine bend.

This is why the angles are solved rather than authored: a clamped pose looks
like a design choice, not a bug.

### Verified by projection, not by eye

Headless has no renderer, so a throwaway probe projected the rig's joints
through the real camera and reported normalised screen coordinates:

| joint | screen x | screen y | depth |
|---|---|---|---|
| shoulder | - | - | **-0.061 m (behind camera)** |
| upper arm | all samples off-screen | | |
| wrist | +0.54 | -0.45 | 0.336 m |
| fingertip | +0.41 | -0.42 | 0.489 m |

Shoulder behind the lens, upper arm entirely out of frame, hands in the lower
corners angled inward, palm at 0.336 m against a rock surface at 0.342 m -
touching it, not buried in it.

491 validate checks and 144 playtest checks still pass.
