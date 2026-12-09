# Stage 2 — Economy, Upgrades, Save System

Stage 1 gave you a boulder you could push up a hill and lose. Stage 2 makes
losing it worth something.

Everything here is verified against Godot **4.7.2.stable** running headless:
124 validation checks, 32 playtest checks, and a clean 900-frame run of the
real game. The numbers quoted below are measured, not estimated.

---

## 1. How to test it

Open the project and press **F5**, same as Stage 1.

### The 60-second version

1. Push the rock. Around **2 m** you'll see a `+1 Grit` number float up off the
   boulder and the screen flash — that's the first milestone.
2. Keep pushing until your arms give out and the rock gets away. The run-end
   panel now says `Tab to spend your Grit`.
3. Press **Tab**. The game pauses and the upgrade shop opens.
4. Buy **Shoulder Drive** for 12 Grit (you'll have ~3 per run, so this is your
   fourth or fifth run).
5. Press **Tab** again and push. It's harder to say you feel +5% — but by the
   time you've bought eight levels you very much do.

### What to look for

| Thing | Expected behaviour |
|---|---|
| Bottom-right hint | Dim `Tab - Upgrades`. **Brightens** to `Upgrades available` the moment you can afford something, dims again once spent. |
| Milestones | Payout at 2, 5, 10, 25, 50, 100, 200, 400, 800 m. Each pays at least 1 Grit. |
| Run-end total | Reaching 10 m pays the same whether you stopped there or carried on — milestones are an advance, not a bonus. |
| Shop tabs | Four, colour-coded. Strength (orange), Endurance (green), Grip (blue), Gear (gold). |
| Locked rows | Show only the requirement (`Reach 25 m`, `Needs Leg Drive 3`). No teaser numbers. |
| Row preview | Green text showing exactly what the next level does: `Push force  +5.0%`. |
| `~2m 30s away` | Under the cost, once you've finished a run or two and there's an income estimate. |
| Shift-click Buy | Buys as many levels as your Grit allows, in one go. |
| Mouse | Released on open, re-captured on close. Clicking Buy must **not** snap the view. |

### Things worth deliberately breaking

**Test the save.** Close the game, then find:

```powershell
explorer "$env:APPDATA\Godot\app_userdata\Push the Boulder"
```

You'll see `save.json` and (after your second save) `save_backup.json`. The
save is plain, indented JSON — open it and read it.

Now corrupt it: open `save.json`, delete the last half of the file, save, and
launch the game. **Your progress should come back anyway**, recovered from the
backup, with one warning in the console. The broken file is deliberately *not*
deleted — a save this build can't read might be readable by the next one.

---

## 2. The four trees

44 upgrades, 11 per tree, defined entirely in
[`data/upgrades.json`](../data/upgrades.json). Adding more needs no code: an
entry with an `id`, a `tree`, a cost and an `effects` list is enough.

| Tree | Growth | Owns |
|---|---|---|
| **Strength** | ×1.15 | Push force, steering, topspin |
| **Endurance** | ×1.14 | Stamina pool, drain, recovery, Second Wind |
| **Grip** | ×1.17 | Slip resistance, slip severity, slip tolerance, reach |
| **Gear** | ×1.20 | Climb speed ceiling, walk speed, Grit earned, milestone bonus |

Gear costs the most to level because it raises the one thing nothing else can:
your top speed. Strength lets you move a heavier rock up steeper ground; Gear
is what actually makes the climb *fast*.

`cost(level) = base_cost × growth^level`, so level 0 costs exactly `base_cost`.

### Second Wind is worth finding

Endurance's **Second Wind** rolls at the moment your arms fail. If it hits, the
bar refills instead of the rock dropping, once per run, with a green screen
flash. It's rolled at the point of collapse rather than at run start precisely
so you *see* it save you.

---

## 3. Measured pacing

The brief was explicit that progress must not be too fast, so the pacing is
enforced by tests rather than by hope.

### The rule, as a test

> *No single level of any upgrade may move a stat by more than 25% of that
> stat's baseline.*

This is stricter than the brief's "no purchase should more than double your
income or height" and much easier to check. `UpgradeManager.pacing_audit()`
reports the worst offender and `validate.gd` fails the build if anything
exceeds it. **You cannot wreck the curve by editing the JSON alone.**

Stats that start at zero (slip resistance, Second Wind) are measured against
their ceiling instead of their baseline, since a percentage of zero is
meaningless.

### What the harness actually measured

```
unaided first run      3.30 m  ->  3 Grit      (15.4 s of stamina)
climb rate             0.095 m/s from a standstill
after 18 early levels  0.258 m/s               (x2.71, not x10)
first upgrade          1m 28s   (4 runs)
10 upgrade levels      19m 48s
25 upgrade levels      58m 40s
everything maxed       58.24M Grit
fully-upgraded push    x27.9 force, 4.53 m/s climb ceiling
```

Those projections are **pessimistic on purpose**: the simulation pins your best
height at 3.30 m, so only the upgrades available on a fresh save are counted.
In real play height grows, which unlocks better options and shortens all three
numbers. Even so, "10 levels in ~20 minutes" lands exactly on the brief's
*first zone in 20–30 minutes*, and 25 levels at ~1 hour leaves the first
prestige comfortably inside the 1.5–2 hour target once Stage 4 adds it.

---

## 4. Two bugs the tests caught

**The first milestone was unreachable.** I'd set the ladder at 10, 25, 50 m.
The playtest then measured that a full stamina bar on a fresh save buys
**3.30 m** — so a new player would never see a milestone at all, and the hook
that's supposed to fire in the first thirty seconds wouldn't fire until several
upgrades deep. The ladder now starts at 2 m. This is the kind of mistake that
is invisible when you write the numbers and obvious when you measure them.

**Milestone payouts rounded to zero.** A milestone pays 35% of what the height
is worth. At 2 m that's `floor(2 × 0.35)` = **0 Grit** — a milestone that pays
nothing, which is worse than no milestone. There's now a single
`milestone_payout()` used by both the payout and the end-of-run deduction, with
a floor of 1 Grit, so the two can never disagree about what was already paid.

---

## 5. Design decisions

### GameState declares the baseline; UpgradeManager owns the live value

Six numbers the player script needs — `walk_speed`, `push_walk_speed`, `reach`,
`regain_grip_at`, `push_height_bias`, and the boulder's `rollback_limit` — used
to be `@export` vars. They're now read-only properties that forward to
GameState:

```gdscript
var reach: float:
	get: return GameState.reach
```

The alternative was to keep the exports and have upgrades apply a separate
multiplier, which means two numbers for one concept and an inevitable bug where
one of them is read instead of the other. Tune these in
`autoload/game_state.gd`. `validate.gd` asserts that every stat name exists as
a float on GameState, and that four of the feel-critical baselines haven't
drifted.

### recompute() is a full rebuild, never a patch

Buying an upgrade recalculates all 16 stats from level 0. It costs microseconds
and it means a load, a refund, or Stage 4's prestige reset can never leave a
stat holding a stale bonus. There's a test for exactly that: max everything,
reset, and assert every stat is bit-for-bit back at baseline.

### Effects apply in two passes

Every `add` first, then every `mult`. Otherwise the result would depend on the
order upgrades happen to sit in the JSON file, which is a horrible property for
a data file to have.

### The shop's preview is a real diff

`preview_next_level()` speculatively buys the level, diffs the stat block,
unwinds it, and returns the difference. So the green `+5.0%` on a row is
generated by the same code path that buying uses — the preview physically
cannot disagree with what the purchase does. It's too expensive for a per-frame
path, so the shop has two refresh routines: a full rebuild on open/purchase/tab
change, and a cheap affordability-only pass every frame.

### Saving is three files, not one

The riskiest moment for a save is *during the write* — the old file is gone and
the new one is half-written. So a save is: write to `save_new.json`, **read it
back and re-parse it**, delete the old backup, rename `save.json` to
`save_backup.json`, then rename `save_new.json` to `save.json`. Interrupted at
any step, at least one complete file survives.

The read-back matters more than it looks: it's the only thing that catches a
full disk, which otherwise produces a truncated file and no error at all.

A save is also written the instant a run ends, not just on the 30-second timer,
because that's when Grit changes by the most.

---

## 6. Testing commands

```powershell
godot --headless --path . res://scenes/test/validate.tscn
```

124 checks: the Stage 1 animation and resource suite, plus the stat contract,
the pacing audit, cost monotonicity, prerequisite cycles, lock gates, purchase
effects, clamps, the HUD node contract, the shop UI, save round-trip, and
backup recovery. Exits non-zero on any failure.

```powershell
godot --headless --path . res://scenes/test/playtest.tscn
```

32 checks driving real runs with synthetic input, and printing the pacing
numbers in section 3.

**Both suites print `ERROR: Parse JSON failed` and two `WARNING` lines.** Those
are expected — they're the deliberately-corrupted saves being rejected. The
`--- N checks, 0 failed ---` line is what matters.

---

## 7. Known Stage 2 gaps

So you don't report these as bugs:

- **No zones.** One slope, one `Meadow` label, no hazards. Stage 3.
- **No helpers, no prestige, no boulder types.** Stage 4. The save format and
  `UpgradeManager.reset_all()` are already in place for prestige.
- **No offline progress.** `SaveManager.seconds_since_save()` exists and is
  recorded; the 8-hour / 50% rule arrives with the helpers that generate the
  income in Stage 4.
- **No achievements, cosmetics or random events.** Stage 5. Lifetime counters
  (`lifetime_grit`, `lifetime_slips`, `lifetime_climbed`) are already tracked
  and saved for the stats screen.
- **No settings, pause menu or main menu.** Stage 6. `Esc` currently just
  toggles the mouse cursor, and closes the shop.
- **No F9 debug overlay yet.** Stage 6. The data it needs is ready:
  `GameState.grit_per_second()`, `seconds_to_afford()` and
  `Player.get_push_debug()`.
- **Gear upgrades don't change the arms yet.** `ViewmodelArms.apply_gear()` is
  a hook waiting for Stage 5's cosmetics.
- **Visuals are still unverified by eye.** Headless has no renderer. The shop's
  layout, colours and tween have been tested for *structure* (44 rows, 4 tabs,
  correct visibility) but nobody has looked at it.

---

## 8. Files

### New

```
data/upgrades.json              44 upgrades, 4 trees. Pure data.
autoload/upgrade_manager.gd     Levels, costs, locks, the stat rebuild.
autoload/save_manager.gd        JSON persistence with rotating backup.
scripts/util/stat_info.gd       Stat labels, units, improvement direction.
scripts/ui/shop.gd              The shop. Builds all rows in code.
scenes/ui/shop.tscn             Its skeleton.
docs/STAGE2.md                  This file.
```

### Changed

```
project.godot                   Two new autoloads, in order.
autoload/game_state.gd          16-stat block, Grit multipliers, milestone
                                payouts, income estimate, serialisation.
autoload/event_bus.gd           upgrade_purchased, stats_recomputed,
                                second_wind_triggered, save_* signals.
scripts/player/player.gd        Stats now read from GameState; Second Wind;
                                steer multiplier; ui_blocking guard.
scripts/boulder/boulder.gd      rollback_limit from Grip; reports position.
scripts/ui/hud.gd               ShopHint label and its affordability pulse.
scenes/ui/hud.tscn              ShopHint node; run-end hint mentions Tab.
scenes/world/world_test.tscn    Shop instance.
tools/validate.gd               58 -> 124 checks.
tools/playtest.gd               14 -> 32 checks, plus the pacing projection.
```

### A warning that still applies

Godot's `.tscn` and `.tres` parser **cannot read a UTF-8 BOM**. If you edit a
scene file with a tool that adds one (PowerShell's `Set-Content -Encoding utf8`
does), you'll get `Parse Error: Expected '['`. Write them as UTF-8 **without**
BOM. There's a BOM audit in the Stage 2 verification run; all 32 text files are
currently clean.
