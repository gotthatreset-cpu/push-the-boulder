# Stage 1 — Project setup, first-person controller, arms, boulder physics

Built and verified against **Godot 4.7.2.stable** (`4.7.2.stable.official.ed1daf0bf`).

---

## 1. First-time setup

1. Install Godot 4.7.2 (standard, not .NET) from
   <https://godotengine.org/download/windows/>.
2. Open Godot → **Import** → pick `PushTheBoulder/project.godot` → **Import & Edit**.
3. Generate the default key bindings. The `[input]` block in `project.godot`
   is written by the engine rather than hand-authored, because Godot
   serializes `InputEvent` objects with every property spelled out and that
   list changes between versions. From the project root:

   ```
   godot --headless --path . --script res://tools/setup_project.gd
   ```

   It has already been run, so the bindings are in place — you only need this
   if you want to reset them to defaults.

> **Note on `project.godot`:** Godot strips settings that already match the
> engine default, so you will not see `renderer/rendering_method="forward_plus"`
> or `physics_ticks_per_second=60` in the file. Both are the defaults in 4.7;
> Forward+ is confirmed by `config/features=PackedStringArray("4.7", "Forward Plus")`.

---

## 2. Running it

Press **F5** in the editor, or:

```
godot --path .
```

The main scene is `scenes/world/world_test.tscn`.

### Controls

| Input | Action |
|---|---|
| Mouse | Look |
| **W** / **Left Mouse** / RT | Push (when the boulder is in reach) |
| **W A S D** | Walk when not pushing |
| **A** / **D** | Steer the boulder while pushing |
| **V** | Toggle third-person |
| **R** | Restart the run |
| **Esc** | Release the mouse cursor |

A gamepad works too: left stick walks/steers, right stick looks, **A** or the
right trigger pushes.

---

## 3. What to look for

**The climb.** Walk into the boulder and hold W. It should feel heavy and
slow — about **0.25 m of height per second** once it is moving, and only
0.1 m/s for the first couple of seconds while you break it loose from a
standstill. Stop pushing and it rolls back on its own.

**Stamina.** A full bar is **15.4 s** of pushing. Watch for, in order:

1. the arms switching from the smooth `push` cycle to the shorter `strain` one
   below 30%,
2. the screen edges closing in (tunnel vision) below 30%,
3. breathing getting faster and more ragged as the bar empties,
4. **random micro-slips below 18%** — this is how most runs actually end,
5. total collapse at zero.

**Losing it.** Once the rock is rolling back you cannot catch it: it
accelerates at `g·sin(14°)` ≈ 2.9 m/s² and you walk at 1.5 m/s. That is
deliberate. It shoves you aside on the way past, the camera jolts, and the run
ends when you have lost 4.5 m from your peak or dropped back below your start.

**The arms.** Look for idle sway with the hands free, the reach onto the rock,
trembling that worsens as stamina drops, fingers curling around the stone and
splaying when you let go, hands skidding down the face on a slip, and a sweat
wipe during idle if you have been working hard. Milestones trigger a fist pump.

**Known Stage 1 gaps** — these land in later stages, so do not report them as
bugs: no audio, no upgrades or shop, no save, one zone, no hazards, no
helpers, no prestige, no settings menu, and no pause menu (Esc only frees the
cursor).

---

## 4. Automated tests

Two headless suites. Both exit non-zero on failure, so they work as CI gates.

```
godot --headless --path . res://scenes/test/validate.tscn
```

58 checks on the things that fail silently: animation track paths resolve
against the rig, every clip has its 8 tracks, the state machine has a
`Start → idle` transition, `travel()` arrives, and the tree genuinely moves the
joints. Also checks the Grit curve is monotonic and not explosive.

```
godot --headless --path . res://scenes/test/playtest.tscn
```

14 checks that drive a real run with synthetic input, and print the pacing
numbers:

```
climb rate:  0.095 m/s of height from a standstill, ~0.25 m/s sustained
full bar:    15.4 s of pushing
first run:   ~3.3 m  ->  3 Grit
```

Set `TRACE = true` at the top of `tools/playtest.gd` for a per-half-second
dump of the push conditions (reach, facing, stamina, height). That trace is
how the "boulder outruns the player" bug below was found.

---

## 5. Two design decisions worth knowing

**The boulder has a terminal speed, enforced from the player's side.**
Under a constant force a 900 kg sphere just accelerates away; contact broke
after ~3 s and every run ended with the rock escaping *uphill*, which is both
wrong and unwinnable. `Player._speed_factor()` tapers the push to zero as the
boulder reaches walking pace. This also separates the upgrade trees: Strength
lets you move a heavier rock up a steeper slope, while Gear (shoes) raises the
walking-pace ceiling and so makes the climb genuinely faster.

**Two animation systems run at once and never touch the same nodes.**
The `AnimationTree` owns arm position and shoulder/elbow/wrist rotation. The
script owns the `Arms` wrapper (sway, breathing) and the fingers (grip,
tremble). Because the sets are disjoint, frame ordering between them does not
matter — no fighting over the same transform.

---

## 6. Exporting to .exe

Export templates are a **separate ~1 GB download** and are not installed yet.

1. In the editor: **Editor → Manage Export Templates… → Download and Install**.
   The version must match the engine exactly (4.7.2.stable).
2. **Project → Export… → Add… → Windows Desktop**.
3. Set **Binary Format → Embed PCK** to get a single self-contained `.exe`.
4. **Export Project…**, untick *Export With Debug* for a release build.

Or from the command line, once templates are installed and a preset named
`Windows Desktop` exists:

```
godot --headless --path . --export-release "Windows Desktop" build/PushTheBoulder.exe
```

A full export preset and an icon come in Stage 6; this is enough to produce a
runnable `.exe` from Stage 1 if you want one now.

---

## 7. File map

```
project.godot              input map (engine-generated), autoloads, layers, rendering
autoload/
  event_bus.gd             global signal hub - all cross-system events
  game_state.gd            run + meta state, Grit curve, stat multipliers
scripts/
  player/
    player.gd              CharacterBody3D: walking, push force, stamina
    camera_rig.gd          pitch, head bob, breathing, shake, FOV, 3rd person
    viewmodel_arms.gd      assembles the rig, drives states + additive layers
    arm_rig_builder.gd     builds the arm/hand/finger hierarchy from primitives
    arm_anim_builder.gd    clip library + state machine, defined as data
  boulder/boulder.gd       RigidBody3D: rolling, dust, impacts, run-end rules
  world/
    slope_builder.gd       procedural ramp: one static body, one MultiMesh draw
    run_controller.gd      places the boulder and player, starts/ends runs
  ui/hud.gd                Grit, height, stamina, vignette, floating numbers
  util/num.gd              1.2K / 3.4M / 5.6B formatting
resources/
  environment/default_env.tres   sky, fog, SSAO, glow, colour grading
  shaders/vignette.gdshader      tunnel vision
scenes/
  player/player.tscn   boulder/boulder.tscn   ui/hud.tscn
  world/world_test.tscn          the main scene
  test/validate.tscn  test/playtest.tscn
tools/
  setup_project.gd       writes the input map
  validate.gd            subsystem smoke tests
  playtest.gd            synthetic-input run + pacing report
```

### A note on text encoding

Godot's `.tscn`/`.tres` parser rejects a UTF-8 **byte-order mark** with
`Parse Error: Expected '['`. If you create scene files with PowerShell, use
`[System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding $false))`
— `Set-Content -Encoding utf8` writes a BOM and the file will not load.
