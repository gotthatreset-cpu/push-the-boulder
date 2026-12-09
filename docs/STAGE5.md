# Stage 5 — Achievements, Stats, Cosmetics, Events

Stage 4 made the summit reachable. Stage 5 is everything that makes getting
there worth talking about: 45 achievements, a stats screen that shows what the
game has been quietly counting, caches hidden along the path, cosmetics to
spend what's in them, and a mountain that occasionally has an opinion.

Verified against Godot **4.7.2.stable** headless: 309 validation checks, 124
playtest checks, and a clean 1800-frame run of the real game.

---

## 1. How to test it

Press **F5**, then **Tab**. Three new tabs: **Looks**, **Deeds** and **Stats**.

### The quickest things to see

| To see | Do this |
|---|---|
| **A toast** | Push the boulder one metre. "A Start" slides in from the right. |
| **Deeds tab** | Open it immediately — locked achievements show progress (`0.8 / 10 m`), hidden ones show `???`. |
| **Stats tab** | Everything the game tracks, in five groups. |
| **A cache** | Set `boulder_start_distance` to `3000` (see [STAGE3.md](STAGE3.md)) and look near the rails. They glow and bob. |
| **Looks tab** | Costs Stardust, which only comes from caches, so find one first. |
| **An event** | They fire on average every ~55 s after a 12 s grace period, so just keep pushing. |
| **The summit** | 4000 m. Reachable with camps and a lot of upgrades. |

### Things worth watching for

- **Toasts queue, they don't stack.** Cross a milestone, earn an achievement,
  unlock a camp and find a cache in the same second and you'll get four cards
  in order, each readable, rather than four on top of each other.
- **The boulder will not pick up a cache.** Only you will, by walking into it,
  and caches sit out near the rails. That's the whole design: a cache should
  cost you a step off the shortest line. A cache the rock swept up would be
  free, and free is not a choice.
- **Gloves change the hands you spend the whole game looking at.** Six pairs,
  from bare hands to Vacuum Weave. This is what Stage 1's
  `ViewmodelArms.apply_gear()` hook was left there for.
- **Not every event is a gift.** A tailwind and a falling star help; a
  rockslide is the mountain having an opinion. Weights are tilted toward the
  good ones — the climb is punishing enough without a coin flip making it
  worse.
- **Stardust only appears in the HUD once you've found some.** A currency you
  can't yet earn is just a confusing zero.

---

## 2. Achievements

**45 of them**, in six categories: The Climb, Grit, Endurance, The Mountain,
Legend and Collection. Three are hidden and show as `???` until earned.

Every one is "a number reached a threshold", which turns out to be enough for
all forty-five — so there is **no per-achievement code anywhere**:

```json
{ "id": "glacier", "category": "climb", "name": "Blue Ice",
  "desc": "Reach the Glacier at 700 m.",
  "stat": "best_height", "at": 700.0, "reward": { "stardust": 1 } }
```

`Achievements.read_stat()` is the only function that knows how to look a
statistic up, and anything `GameState.bump()`s is available by its counter
name. Adding an achievement is a JSON entry.

That design has one sharp edge: `read_stat()` falls back to a counter for
unknown names, so a typo would produce an achievement that **silently can
never be earned**. So validate.gd checks every achievement's stat against the
explicit list plus the known counters, and fails the build on any that would
be unreachable. It also checks every category has members, every achievement
has a category, no threshold is zero, and hidden ones really do stay hidden.

Achievements are **permanent** — they survive a prestige, because they record
what you have done rather than what you currently have. And a save written
before an achievement existed awards it on the next load rather than leaving
it stranded, silently, so you aren't buried in forty-five toasts.

---

## 3. Stardust and caches

Caches are **deterministically placed, collected once**. Placement goes through
the same per-segment machinery as hazards, which means it's deterministic — and
that's a problem, because terrain streams chunks in and out constantly. Without
a record of what's been taken, every cache would be farmable by walking away
and coming back.

So `GameState.collected_caches` holds the segment indices, saved. **Prestige
clears it**, so a new ascent has caches to find again.

Caches get commoner as you climb (1.2% per segment in the Meadow, 5% in Space
Ascent) because the upper zones are harder to reach in the first place. The
playtest measured **17 caches across 3.8 km of upper path**.

A falling-star event drops one near you, with a negative segment index so it
can never collide with — or be suppressed by — a cache the terrain placed.

---

## 4. Cosmetics

Ten items in two slots: six pairs of gloves and four boulder trails, 3 to 28
Stardust. Each slot has a free default that's owned from the start.

**Not one of them touches a stat**, and that's a constraint rather than an
oversight. Stardust comes from optional cache-hunting; if cosmetics carried
power, hunting caches would stop being optional and become homework.

`Cosmetics.FORBIDDEN_FIELDS` lists the field names a cosmetic may never have
(`grit_mult`, `effect`, `bonus`, …), checked both at load and by validate.gd —
because the cheapest way for this rule to rot is for someone to add
`"grit_mult": 1.05` to a pair of gloves.

Cosmetics survive a prestige too. Taking away gloves somebody spent 28 Stardust
on would be indefensible.

---

## 5. Random events

Four, on an average 55-second interval with a 12-second grace period at the
start of a run — opening with one would read as a scripted part of the level
rather than a surprise.

| Event | Weight | Effect |
|---|---|---|
| **Tailwind** | 3.0 | +900 N for 14 s |
| **Clear Air** | 2.0 | slips 55% rarer for 20 s |
| **Falling Star** | 2.0 | drops a cache 14 m up the path |
| **Rockslide** | 1.2 | releases every loose rock above you at once |

These live in their own file rather than in `zone_hazards.gd` because they
answer a different question. Wind and lightning are properties of a *place* —
always on in Storm Peaks, never in the Meadow. These can happen anywhere, are
rare, and each is a single moment with a beginning and an end.

Their effects reach the player through `GameState.event_push_bonus` and
`event_slip_scale`, alongside the Legend and boulder modifiers, rather than by
giving the character a NodePath into the world's layout.

---

## 6. The summit

`ZoneManager.summit_height` is 4000 m. Reaching it now fires
`EventBus.summit_reached`, pays **half again** of what the altitude is worth, a
long white flash, and a toast that says what you just did. Once per ascent;
prestige lets you do it again.

The playtest measured a first summit at **20.76K Grit**.

---

## 7. Three bugs

### `set_monitoring` is blocked inside `body_entered`

Collecting a cache set `monitoring = false` to stop it firing twice — directly,
from inside its own `body_entered` callback. Godot refuses to change that
during an area's in/out signal: it logs an error and does nothing. The test
suite still passed, because the `_taken` flag was also guarding it; the only
sign was an `ERROR:` line in the log. Now `set_deferred("monitoring", false)`.

Worth noting how this was caught: not by an assertion, but by grepping the
playtest output for `ERROR` even though every check passed.

### Achievements quietly paid Grit in the middle of tests

Adding Stage 5's autoloads broke three Stage 4 checks: *Grit was reset*,
*Grit survived (4671)*. Achievements grant Grit, and they check twice a
second, so any test that set a known balance and then did something could see
extra income appear between the two. `Achievements.auto_check` is now a
harness switch, like `SaveManager.autosave_enabled`, and the achievements test
turns it back on to check rewards really are paid.

The same thing bit the load path separately: `from_dict()`'s catch-up pass runs
unconditionally by design, and was adding exactly 150 Grit after a save
round-trip. It's now gated too, with its own explicit test.

### A rockslide test that proved nothing

`a rockslide runs without complaint (0 rocks)` passed while releasing nothing
at all — the test ran in the Meadow, which has no loose rock. It now plants one
above the boulder first and asserts it was actually let go.

---

## 8. Testing commands

```powershell
godot --headless --path . res://scenes/test/validate.tscn
```

**309 checks** (was 249). New: 45 achievements with every stat name proved
reachable, categories non-empty, no free thresholds, hidden ones staying
hidden; rewards paid once and in the right currency; the load-time catch-up
pass working silently; cosmetics carrying no stats, every slot having a free
default, buying and wearing, the arms seeing the change; caches paying out,
refusing to pay twice, and staying taken when their segment is rebuilt; and the
summit firing once per ascent and re-arming after a prestige.

```powershell
godot --headless --path . res://scenes/test/playtest.tscn
```

**124 checks** (was 100). New: caches generated into real terrain and
collectable by the player but *not* the boulder; all four events firing, their
effects reaching the player and expiring; a rockslide releasing a planted rock;
and achievements earned from one genuine run with progress tracked on the rest.

Both suites still print one `ERROR: Parse JSON failed` and two warnings — the
deliberately-corrupted saves from the Stage 2 backup-recovery test. Everything
else in the log should be silent, and now is.

---

## 9. Known Stage 5 gaps

Stage 6 is the last one, and it's all of this:

- **No audio at all.** Not a footstep, not a grunt, not a note of music. The
  zone `mood` labels have been sitting in the data since Stage 3.
- **No main menu, pause menu or settings.** `Esc` still just toggles the
  cursor. No resolution, FOV, volume, sensitivity or key rebinding.
- **No F9 debug overlay.** Its data has been ready since Stage 2:
  `GameState.grit_per_second()`, `seconds_to_afford()`,
  `Player.get_push_debug()`.
- **No `.exe` export preset**, and the export templates (~1 GB) are still not
  downloaded.
- **No grass, trees, clouds, birds, day/night or weather particles.** Zones
  still differ by colour, light, fog and hazards rather than scenery.
- **Trail cosmetics are bought but not yet drawn.** `Cosmetics.trail_colour()`
  returns the right colour and nothing reads it — the boulder's dust still uses
  its Stage 1 gradient. Wiring it is a Stage 6 line.
- **Still nothing verified by eye.** Headless has no renderer. Toasts, cache
  glow, the six glove colours and the three new tabs are tested for structure
  only.

---

## 10. Files

### New

```
data/achievements.json              45 achievements in 6 categories.
data/cosmetics.json                 10 cosmetics in 2 slots.
autoload/achievements.gd            Thresholds, rewards, the stat resolver.
autoload/cosmetics.gd               Owning, wearing, the no-stats rule.
scripts/hazards/stardust_cache.gd   Hidden caches.
scripts/world/random_events.gd      Tailwind, clear air, falling star, rockslide.
docs/STAGE5.md                      This file.
```

### Changed

```
project.godot                     Cosmetics and Achievements autoloads.
data/zones.json                   Per-zone cache chances.
autoload/game_state.gd            Stardust, open-ended counters, collected
                                  caches, the summit, event modifiers.
autoload/save_manager.gd          Achievement and cosmetic save sections.
autoload/event_bus.gd             achievement_unlocked, stardust_awarded,
                                  cache_found, cosmetic_equipped,
                                  random_event_*, summit_reached.
scripts/world/mountain.gd         Places caches.
scripts/world/zone_hazards.gd     Counts gusts and near lightning strikes.
scripts/hazards/hazard_patch.gd   Counts mud and ice crossings.
scripts/player/player.gd          Tailwind force, clear-air slip scale,
                                  counts second winds.
scripts/player/viewmodel_arms.gd  apply_cosmetics(), driven by the equipped
                                  gloves - the Stage 1 hook, finally used.
scripts/ui/shop.gd                Looks, Deeds and Stats tabs.
scripts/ui/hud.gd                 A queued toast system and nine listeners.
scenes/ui/hud.tscn                Toasts container.
scenes/world/world_test.tscn      RandomEvents node.
tools/validate.gd                 249 -> 309 checks.
tools/playtest.gd                 100 -> 124 checks.
```

The UTF-8 BOM warning still applies to `.tscn` and `.tres`; the audit covers
all 54 text files and they're clean.
