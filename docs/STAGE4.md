# Stage 4 — Helpers, Prestige, Camps, Boulders

Stage 3 built a mountain 4000 m tall and left you able to climb three of them.
Stage 4 is the machinery that gets you to the top: people and machines who push
with you, camps so you don't start from the bottom every time, five boulders
that are each a different kind of problem, and the Legend loop that makes the
second ascent faster than the first.

Verified against Godot **4.7.2.stable** headless: 249 validation checks, 100
playtest checks, and a clean 1800-frame run of the real game.

---

## 1. How to test it

Press **F5**, then **Tab**. The shop has three new tabs: **Helpers**,
**Boulder** and **Legend**.

### The fast tour

Everything in Stage 4 gates on height you can't reach on a fresh save, so for
testing, open the shop and give yourself some Grit — or just set
`boulder_start_distance` on the `RunController` node as described in
[STAGE3.md](STAGE3.md) and climb properly.

| To see | Do this |
|---|---|
| **Mountain Goat** | Reach 30 m, buy it for 120 Grit. A goat appears behind the rock and butts it in time with your pushes. |
| **Villagers** | 120 m. Up to four appear, in four different tunics, arms flat against the stone. |
| **Camps** | Reach 50 m and the Forest camp opens — its fire lights, and you're moved to it. Next run starts there. |
| **Boulder tab** | Reach 200 m for Marble, 700 m for Gold. |
| **Legend tab** | Reach 500 m. It shows what a prestige is worth before you take it. |
| **Offline earnings** | Buy helpers, become a Legend once, close the game, reopen it. |

### What to watch for

- **The helpers have their own rhythm.** Each shoves on a slightly different
  beat — identical timing looks mechanical. They lean in while you push and
  shift their weight while you don't.
- **You see four of each at most.** Twelve villagers would be a crowd nobody
  can read. Levels past four make the ones you can see work harder rather than
  adding bodies: the count is what reads at a glance, the force is what the
  level buys.
- **Camps are dark until you reach them.** An unlit camp is one you haven't
  earned. Lighting the fire is the visible reward.
- **Gold is genuinely hard.** 1602 kg against a bare-handed 3600 N push means
  **you cannot move it at all** without Strength upgrades — the playtest
  measures a climb rate of **-0.476 m/s**, i.e. straight backwards. It unlocks
  at 700 m, by which point you'll have the Strength for it. That's the trade
  working, not a bug.
- **A prestige really does take it all.** Grit, every upgrade level, your best
  height, your camps and your milestones. What you keep is Legend points and
  your unlocked boulders.

---

## 2. The five helpers

| Helper | Unlocks | Levels | Push each | Idle each |
|---|---|---|---|---|
| Mountain Goat | 30 m | 10 | 85 N | 0.02/s |
| Villagers | 120 m | 12 | 160 N | 0.08/s |
| Pulley System | 400 m | 10 | 260 N | 0.35/s |
| Mechanical Arm | 1000 m | 10 | 420 N | 1.2/s |
| Rocket Thrusters | 2200 m | 8 | 600 N | 4.0/s |

**Helpers are a fifth upgrade tree, not a separate system** — because that is
exactly what they are: something you buy levels of, with costs, prerequisites
and height gates. Making them a tree means they reuse the cost curve, the lock
rules, the shop UI, the save format and the pacing audit for nothing. The only
addition is a `helper` key naming the body to build.

Two things make the tree feel different from Strength:

**Helper force ignores your stamina.** A mechanical arm doesn't get tired. Your
own push fades over the last 45% of the bar; the helpers' doesn't. There's a
test for it.

**Helpers assist, they never replace you.** Fully maxed, they contribute
**14.37 kN** against your own fully-upgraded **100.57 kN** — about 14%. If the
tree out-pushed your own Strength the game would stop being about pushing a
boulder, so validate.gd fails the build if it ever does.

---

## 3. The five boulders

| Boulder | Unlocks | Mass | Grit | The catch |
|---|---|---|---|---|
| **Granite** | — | 900 kg | ×1.0 | none; it's the baseline |
| **Marble** | 200 m | 740 kg | ×1.15 | 28% less grip — gives up ground the moment you stop |
| **Gold** | 700 m | 1500 kg | ×1.7 | 67% heavier |
| **Crystal** | Legend ×1 | 620 kg | ×1.45 | 35% worse slips |
| **Meteorite** | Legend ×3 | 2400 kg | ×2.4 | 167% heavier |

**Every one is a trade.** A boulder that's at least as good as Granite at
everything isn't a choice, it's a free upgrade, and it makes the other four
pointless the moment it unlocks. `is_strictly_better_than_granite()` exists
solely so validate.gd can fail the build if one ever is. There's a matching
check that every heavier boulder pays more.

Boulder unlocks **survive a prestige**. Losing the Gold boulder for becoming a
Legend would be a punishment, not a reward.

---

## 4. Camps, and the economy problem they caused

A camp sits at the foot of each zone and opens the first time you reach it.
Runs begin at the camp you pick. This is what makes the upper mountain
reachable at all — an un-upgraded run covers about three metres and Space
Ascent starts at 2800.

Camps are **derived from the zones** rather than listed separately, so adding a
ninth zone adds a ninth camp and the two can never disagree about where a
boundary is.

### The problem

Paying for *height climbed this run* — correct through Stage 3 — breaks
completely once camps exist. Resuming at 800 m and climbing 10 m would pay
exactly what climbing the first 10 m off the ground pays, so no camp would ever
be worth using.

### The fix

A run now pays for **ground covered, valued at the altitude you covered it at**:

```
earned = grit_for_height(peak_altitude) - grit_for_height(start_altitude)
```

Because the Grit curve is super-linear, the same 10 m is worth **31 Grit at
800 m against 14 at the bottom**. And starting a run then stopping dead pays
exactly nothing, so there's no camp-farming exploit. Both are tested.

Two consequences worth knowing:

- **`best_height` is now altitude, not longest single climb.** It's "how high
  up this mountain have you ever got", which is what unlocks upgrades, camps
  and boulders.
- **Milestones pay once ever, not once per run.** A per-run ladder would hand
  out the first eight payouts again every time you resumed from the Glacier.
  `milestones_claimed` is saved, and reset by prestige.

Camps are worth using mostly for **access** — reaching zones at all, and not
re-climbing ground you've already done — and secondarily for the income. The
altitude bonus tops out around 3× at the summit, not 100×.

---

## 5. Prestige

Reach **500 m** and you can become a Legend. Points scale with the 0.55 power
of height, so each ascent is worth more than the last with firm diminishing
returns: 500 m gives 3 points, 1200 m gives 4, 1500 m gives 5, 4000 m gives 9.
There's no height that gives fifty.

Each point compounds: **+8% Grit and +3% push**. The measured effect of 5
points on an otherwise identical 8-level build was a climb rate of
**0.230 → 0.267 m/s, ×1.162**.

Your first Legend also **switches your helpers on while you're away**. Rather
than a separate flag, `GameState.effective_idle_rate()` returns zero while
`legend_count` is zero — the brief's "full idle only after the first prestige",
enforced in one place.

### Offline progress

Capped at **8 hours at half rate**, exactly as the brief asks. The cap matters
more than the rate: without it, someone returning after a fortnight collects a
fortnight of income at once and skips several hours of the game they were
presumably enjoying. The half rate is so that playing is always better than not
playing. A fortnight away pays precisely what eight hours pays, and there's a
test that says so.

---

## 6. Four bugs

### `push_state_changed` was never emitted

Declared in Stage 1's EventBus, connected by nothing until the helpers needed
to know when to shove. The helpers would have silently never animated a push —
no error, no warning, just four villagers standing there politely. The player
now emits it, edge-triggered.

### Two `total_*` call sites would have ignored the Crystal boulder

Legend and boulder modifiers can't live in the upgrade stat block, because
`UpgradeManager.recompute()` rebuilds it from level 0 on every purchase and
would wipe them. So they're separate fields, folded together by
`total_grit_mult()`, `total_push_mult()` and `total_slip_severity()`.

Two slip call sites — the player's micro-slip and the lightning strike — were
still reading the raw `slip_severity_mult`, which means the Crystal boulder's
+35% slip severity would have applied in some places and not others. Found by
grepping for the raw fields rather than by a test, which is the honest account.

### Camps landed a hair below their own boundary

`distance_at_height()` interpolates between cached frames and
`frame_at_distance()` interpolates back, so a run starting "at 700 m" actually
began at 699.98 — just below the Glacier boundary. The playtest caught it:
you'd resume at **"Glacier Camp"** and the HUD would say **Snowline**. Camps
now sit 0.5 m above their boundary, which is invisible to the player and
unambiguous to the zone lookup.

### One-time milestones leaked between tests

Three playtest failures turned out to be the test harness, not the game:
`_fresh_economy()` cleared Grit and best height but not the newly-persistent
`milestones_claimed` or the unlocked camps. A camp unlocked by an earlier test
silently started the next one half way up the mountain. It now calls
`GameState.reset_climb()`, which is exactly what that function is for.

---

## 7. Testing commands

```powershell
godot --headless --path . res://scenes/test/validate.tscn
```

**249 checks** (was 168). New: all five helpers exist and build bodies; helpers
assist rather than replace; idle income gated on the first Legend; five
boulders, none strictly better than Granite, every heavier one paying more;
camps derived from zones, sitting in the right zone, unlockable but never
losable; the full prestige reset and what survives it; that a purchase cannot
wipe the Legend bonus; the camp payout rule and its anti-farming property; that
milestones don't re-pay; and the 8-hour / half-rate offline maths.

```powershell
godot --headless --path . res://scenes/test/playtest.tscn
```

**100 checks** (was 66). New: helpers measurably speeding up a real climb and
appearing while doing it; helper force surviving stamina drain; the boulder
swap changing mass, radius and climb rate; a real run starting at the Glacier
camp in the right zone and paying more than the same climb at the bottom; and
the whole prestige round trip — climb, give it up, climb again faster for the
same investment.

Both suites still print one `ERROR: Parse JSON failed` and two warnings — the
deliberately-corrupted saves from the Stage 2 backup-recovery test.

### Measured

```
helpers maxed        14.37 kN   (your own maxed push: 100.57 kN)
helpers idle maxed   48/s
22 early helper lvls climb 0.095 -> 0.327 m/s
Gold, bare-handed    1602 kg, climb rate -0.476 m/s  (needs Strength)
Gold vs Granite      339 vs 199 Grit for the same climb
camp at 800 m        31 Grit per 10 m, vs 14 at the bottom
prestige at 1500 m   5 points, climb 0.230 -> 0.267 m/s (x1.162)
```

---

## 8. Known Stage 4 gaps

- **No achievements, cosmetics, rare currency or random events.** Stage 5. The
  lifetime counters and `second_wind_triggered` are already tracked for it.
- **No stats screen.** Stage 5.
- **The summit does nothing.** `ZoneManager.summit_height` is 4000 m and the
  HUD counts down to it, but reaching it is not yet an event. Stage 5.
- **Helpers don't appear in third person in a useful way.** They're placed in
  the boulder's frame and will be behind it; V works but the framing is poor.
  Stage 6.
- **Still no settings, pause menu, main menu or F9 overlay.** Stage 6.
- **No audio.** Stage 6.
- **Still nothing verified by eye.** Headless has no renderer. The helper
  bodies, the camp fires, the five boulder materials and the shop's three new
  tabs have been tested for structure — bodies build, colours differ, buttons
  enable and disable correctly — but nobody has looked at any of it. The
  helper *poses* in particular are guesses; expect to want them adjusted.

---

## 9. Files

### New

```
data/boulders.json                 The five boulders. Pure data.
autoload/boulder_catalog.gd        Types, unlocks, selection, materials.
autoload/camp_manager.gd           Camps derived from the zones.
autoload/prestige.gd               Legend points, the reset, the bonuses.
scripts/helpers/helper_rig.gd      Places and animates the helpers.
scripts/helpers/helper_builder.gd  Builds the five bodies from primitives.
scripts/world/camp_visual.gd       Tent, banner and a fire that lights.
docs/STAGE4.md                     This file.
```

### Changed

```
project.godot                 Three new autoloads, in dependency order.
data/upgrades.json            The Helpers tree: 5 helpers, 50 levels.
autoload/game_state.gd        helper_push_force and idle_grit_rate;
                              the four non-upgrade modifiers and the
                              total_*() combiners; altitude-based payout;
                              one-time milestones; prestige, camp and
                              boulder state; reset_climb() vs reset_meta().
autoload/upgrade_manager.gd   Clamps for the two new stats.
autoload/save_manager.gd      Offline progress, 8 h at half rate.
autoload/event_bus.gd         became_legend, camp_*, boulder_unlocked,
                              offline_earnings.
scripts/world/run_controller.gd  Starts from the selected camp; applies the
                              boulder type before placing it.
scripts/world/mountain.gd     distance_at_height(); places camp markers.
scripts/boulder/boulder.gd    set_rock_material().
scripts/player/player.gd      Helper force added to the push; emits
                              push_state_changed; uses the total_*() combiners.
scripts/world/zone_hazards.gd Uses total_slip_severity().
scripts/ui/shop.gd            Boulder and Legend tabs.
scripts/util/stat_info.gd     A RATE kind for Grit-per-second.
scripts/util/num.gd           format_rate keeps small decimals - one goat
                              earns 0.02/s and format() rounded it to "0".
tools/validate.gd             168 -> 249 checks.
tools/playtest.gd             66 -> 100 checks.
```

The UTF-8 BOM warning still applies to `.tscn` and `.tres`; the audit covers
all 47 text files and they're clean.
