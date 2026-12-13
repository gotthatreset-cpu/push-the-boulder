extends Node
## GameState - single source of truth for run and meta progression.
## Autoloaded as "GameState", before UpgradeManager.
##
## The `--- Stat block ---` section below is special: those vars are the
## complete set of numbers upgrades are allowed to move, and the values written
## here are the baseline - what the climb feels like with nothing bought.
## UpgradeManager reads these at boot to capture that baseline and then
## overwrites them on every recompute, so:
##
##   * nothing else in the codebase may assign to a stat var, and
##   * every name here must appear in UpgradeManager.STAT_NAMES.
##
## tools/validate.gd checks both halves of that contract.

const SAVE_VERSION := 2

# --- Meta progression (persists across runs) ---
var grit: float = 0.0
var best_height: float = 0.0
var total_runs: int = 0
var total_play_time: float = 0.0

# --- Lifetime counters (the stats screen reads these) ---
var lifetime_grit: float = 0.0
var lifetime_slips: int = 0
var lifetime_climbed: float = 0.0

## Stardust: the rare currency, found in caches hidden along the path and
## awarded by a handful of achievements. The only thing it buys is cosmetics,
## which is the point - it must never be on the critical path.
var stardust: int = 0
var lifetime_stardust: int = 0

## OPEN-ENDED COUNTERS.
##
## Achievements are defined in data/achievements.json and reference statistics
## by name. Rather than add a var here for every one, anything that is only
## ever "a number that goes up" lives in this dictionary - so a new achievement
## about, say, wind gusts needs one bump() call and a JSON entry, not a change
## to the save format.
##
## Keys in use: caches_found, second_winds, lightning_survived, rocks_released,
## wind_gusts, mud_crossed, ice_crossed, events_seen, summits.
var counters: Dictionary = {}

## Segments whose cache has already been taken, so a cache cannot be collected
## twice. Terrain streams chunks in and out constantly and placement is
## deterministic, so without this every cache would be farmable by walking
## away and coming back.
##
## Reset by prestige: a new ascent should have caches to find again.
var collected_caches: Dictionary = {}

## True once the summit has been reached on this ascent.
var summit_reached: bool = false

# --- Prestige ("Legend"). Owned by autoload/prestige.gd. ---
## Total Legend points earned, ever. Never reset.
var legend_points: int = 0
## How many times you have become a Legend. Gates offline earnings.
var legend_count: int = 0

# --- Checkpoint camps. Owned by autoload/camp_manager.gd. ---
## How many camps are unlocked, including the one at the bottom (always 1+).
var camps_unlocked: int = 1
## Which camp the next run starts from.
var camp_selected: int = 0

# --- Boulder. Owned by autoload/boulder_catalog.gd. ---
var boulder_id: String = "granite"
## Boulder ids unlocked so far. Survives prestige - losing the Gold boulder
## for becoming a Legend would be a punishment, not a reward.
var boulders_unlocked: Array[String] = ["granite"]

## Hero powers: which he has won, and the seconds left on any that are
## recharging. Won for good - neither the bottom of the mountain nor becoming a
## Legend takes one away. scripts/game2d/hero_powers.gd owns what they do.
var powers_unlocked: Array[String] = []
var power_cooldowns: Dictionary = {}
## True while a power's cutscene is playing. The world stands still for it.
var cutscene: bool = false

# --- Current run ---
var run_active: bool = false
## Height climbed SINCE THIS RUN BEGAN. This is what the economy pays for and
## what the rollback rule measures.
var current_height: float = 0.0
var run_peak_height: float = 0.0
var run_time: float = 0.0
## This run ended at the top rather than by losing the boulder.
var at_summit: bool = false
## This run ended because he could get the boulder no higher.
var gave_up: bool = false
## This run ended because the stamina bar ran out.
var ran_dry: bool = false
## Seconds since this run last gained height.
var _stuck_for: float = 0.0
var _stuck_from: float = 0.0
## A long bar is no use if the slope is too much for him. Without this a climber too weak
## for the slope stood under it for ever, earning nothing: now he goes back to
## camp, and the climb up to the hard part is what pays for getting past it.
const GIVE_UP_AFTER := 20.0
## Grit paid for the climbing done in this run, so far.
var run_grit: float = 0.0
## How much of this run's climb has been paid for, as a height above its start.
var _paid_height: float = 0.0
## Where the run was when the game was last saved, or 0. Closing the app must
## not send the rock back down to the last camp.
var resume_altitude: float = 0.0
## How full the stamina bar is now, and how full it was then. Closing the app
## or changing boulder must not be a way to fill it.
var stamina_left: float = 1.0
var resume_stamina: float = 1.0

## Height of the mountain where this run started, set by RunController from
## the path's own geometry.
##
## This exists because run height and altitude are not the same thing, and
## zones care about the second one. Today every run starts at the bottom so
## they differ by a couple of metres - but Stage 4's checkpoint camps start you
## part-way up, and without this the view would snap back to the Meadow every
## time you resumed from the Glacier.
var run_start_altitude: float = 0.0

# --- Stat block: baseline values, owned by UpgradeManager at runtime ---
var push_force_mult: float = 1.0
## Scales how low stamina has to fall before the hands start to slip. Lower is
## better.
var slip_danger_mult: float = 1.0
## Share of gravity held off while the hands are on the rock but not pushing.
## Boulder2D.BRACE_FRACTION says why there is one at all.
var brace_fraction: float = Boulder2D.BRACE_FRACTION
var stamina_max: float = 100.0
var stamina_drain_mult: float = 1.0
## How much ground he has climbed before tires him, on top of
## Pusher.KNOWN_GROUND_DRAIN.
var known_ground_drain_mult: float = 1.0
## Stamina cost multiplier for the lower half of the bar. An empty bar loses
## the boulder, so making the last of it last is worth paying for.
var low_stamina_drain_mult: float = 1.0
var second_wind_chance: float = 0.0
var slip_resistance: float = 0.0
var slip_severity_mult: float = 1.0
var rollback_limit: float = 4.5
var reach: float = 1.15
var push_walk_speed: float = 1.5
var grit_mult: float = 1.0
var milestone_grit_mult: float = 1.0
var helper_push_force: float = 0.0
var idle_grit_rate: float = 0.0

## --- Modifiers that are NOT upgrade stats ---
##
## UpgradeManager.recompute() rebuilds the whole stat block above from level 0
## every time, so anything that is not an upgrade must live outside it or be
## wiped on the next purchase. These four are set by Prestige and
## BoulderCatalog and are combined with the stats above at the point of use -
## see total_grit_mult(), total_push_mult() and total_slip_severity().
var legend_grit_mult: float = 1.0
var legend_push_mult: float = 1.0
var boulder_grit_mult: float = 1.0
var boulder_slip_mult: float = 1.0
## Written by scripts/world/random_events.gd while an event is running.
## Additive newtons, and a multiplier on how often your grip fails.
var event_push_bonus: float = 0.0
var event_slip_scale: float = 1.0

## Grit is mildly super-linear in height: climbing twice as far is worth more
## than twice the Grit, but not explosively so. The exponent stays low so the
## long-run curve cannot run away from the upgrade costs.
const GRIT_HEIGHT_EXPONENT := 1.7
const GRIT_PER_METRE := 3.0

## Milestones pay out mid-run, which is what makes a long climb feel like
## progress rather than a gamble you only cash at the end. The payout is a
## fraction of what the height itself is worth, so it scales with the curve
## instead of needing its own table.
const MILESTONE_GRIT_SHARE := 0.35

## Reaching the top is the whole point of the game, so it pays like it. Half
## again of what the altitude itself is worth, once per ascent.
const SUMMIT_GRIT_SHARE := 0.5

## Altitude milestones that trigger feedback and a payout.
##
## The first one is at 2 m for a measured reason: an un-upgraded player gets
## 15.4 seconds of stamina, which buys about 3.3 m of height. A ladder starting
## at 10 m would mean a new player never saw a milestone at all - the hook
## would not fire until several upgrades deep. The upper entries line up with
## the zone boundaries.
##
## These pay ONCE EVER, not once per run. From Stage 4 a run can begin at a
## checkpoint camp, so a per-run ladder would hand out the first eight payouts
## again every time you resumed from the Glacier.
const MILESTONES: Array[float] = [
	2.0, 5.0, 10.0, 25.0, 50.0, 100.0, 150.0, 200.0, 350.0, 400.0,
	700.0, 800.0, 1200.0, 1900.0, 2800.0, 4000.0,
]
## How many milestones have ever been claimed. Meta progression, saved, and
## reset by prestige.
var milestones_claimed: int = 0

## The climb is paid for as it happens, every this many metres.
##
## It used to be paid in one lump when the boulder got away. That was the game
## when he had to be held to it; once he climbs on his own, a couple of upgrades
## in, the boulder stops getting away - so the better you did the less you were
## paid, down to nothing at all.
const PAY_EVERY := 1.0

## What the climb paid over the last stretch of play, as (when, how much), for
## the shop's "time to afford" line. Deliberately short: a player who just
## bought a big upgrade wants the estimate to react.
const INCOME_WINDOW := 90.0
var _income: Array[Vector2] = []

## True while a full-screen UI (the shop, later the pause and settings menus)
## owns the mouse. The player script checks this so mouse-look does not fight
## with clicking a Buy button.
var ui_blocking: bool = false


func _process(delta: float) -> void:
	total_play_time += delta
	if run_active:
		run_time += delta


# ------------------------------------------------------------ run lifecycle

func start_run() -> void:
	run_active = true
	current_height = 0.0
	run_peak_height = 0.0
	run_time = 0.0
	run_grit = 0.0
	at_summit = false
	gave_up = false
	ran_dry = false
	_stuck_for = 0.0
	_stuck_from = 0.0
	_paid_height = 0.0
	total_runs += 1
	EventBus.run_started.emit()


## `world_position` is where the final payout should appear to come from -
## the boulder passes its own position, so the "+Grit" floats up off the rock
## that just got away.
func end_run(world_position: Vector2 = Vector2.ZERO) -> void:
	if not run_active:
		return
	run_active = false

	# PAID FOR GROUND COVERED, VALUED AT THE ALTITUDE YOU COVERED IT AT.
	#
	# The obvious rule - pay for height climbed this run - breaks the moment
	# checkpoint camps exist: resuming at 800 m and climbing 10 m would pay
	# exactly what climbing the first 10 m off the ground pays, so no camp
	# would ever be worth using.
	#
	# Taking the difference of the Grit curve between where you started and
	# the highest you got fixes that. Because the curve is super-linear, the
	# same 10 m is worth far more at 800 m than at 0 m. And starting a run and
	# immediately ending it pays nothing, so there is no camp-farming exploit.
	_pay_climb(world_position)
	EventBus.run_ended.emit(run_peak_height, run_grit)


## Count time without progress. Called once per physics step by the world.
func tick_stuck(delta: float, world_position: Vector2) -> void:
	if not run_active:
		return
	_stuck_for += delta
	if _stuck_for >= GIVE_UP_AFTER:
		gave_up = true
		end_run(world_position)


## Pay what is owed without ending the run, for one about to be replaced.
func settle_climb(world_position: Vector2) -> void:
	_pay_climb(world_position)


## Pay for whatever has been climbed since the last payment, at what the
## upgrades are worth now.
func _pay_climb(world_position: Vector2) -> void:
	if run_peak_height <= _paid_height:
		return
	var owed := grit_for_height(peak_altitude()) \
		- grit_for_height(run_start_altitude + _paid_height)
	if owed <= 0.0:
		return  # Not a whole Grit yet. Leave it owing rather than lose it.
	_paid_height = run_peak_height
	run_grit += owed
	_income.append(Vector2(total_play_time, owed))
	_award(owed, world_position)


## Called by the boulder every physics frame with its height above the run's
## starting altitude and its world position (so payouts can float up from the
## rock itself). Cheap enough to call at 60 Hz.
func report_height(height: float, world_position: Vector2 = Vector2.ZERO) -> void:
	if height > current_height:
		lifetime_climbed += height - current_height
	current_height = height

	if height > run_peak_height:
		# A hand's breadth, not a hair: creeping up by millimetres is stuck.
		if height > _stuck_from + 0.1:
			_stuck_from = height
			_stuck_for = 0.0
		run_peak_height = height
		# best_height is the highest ALTITUDE ever reached, not the longest
		# single climb - it is what unlocks upgrades, camps and boulders.
		var here := peak_altitude()
		if here > best_height:
			best_height = here
			while milestones_claimed < MILESTONES.size() \
					and here >= MILESTONES[milestones_claimed]:
				var milestone: float = MILESTONES[milestones_claimed]
				milestones_claimed += 1
				_award(milestone_payout(milestone), world_position)
				EventBus.milestone_reached.emit(milestone)

			# The top of the mountain. Checked here rather than in a zone
			# because the summit is above the last zone's start, not at it.
			if not summit_reached and here >= ZoneManager.summit_height:
				summit_reached = true
				bump("summits")
				_award(grit_for_height(here) * SUMMIT_GRIT_SHARE, world_position)
				EventBus.summit_reached.emit(here)
				EventBus.screen_flash_requested.emit(
					Color(1.0, 1.0, 1.0, 0.75), 1.4
				)

		if run_peak_height - _paid_height >= PAY_EVERY:
			_pay_climb(world_position)

	EventBus.height_changed.emit(height)

	# There is no more mountain, so this is where it ends.
	if run_active and peak_altitude() >= ZoneManager.summit_height:
		at_summit = true
		end_run(world_position)


# -------------------------------------------------------------------- economy

## Absolute height on the mountain. Zones, zone visuals and zone hazards all
## key off this rather than off current_height.
func altitude() -> float:
	return run_start_altitude + current_height


## The peak altitude reached this run.
func peak_altitude() -> float:
	return run_start_altitude + run_peak_height


## --- Combined multipliers ---
##
## Each of these folds an upgrade stat together with the non-upgrade modifiers
## that affect the same thing. Everything in the codebase reads these rather
## than the raw fields, so a Legend bonus or a Gold boulder can never be
## accidentally left out of one call site and included in another.

func total_grit_mult() -> float:
	return grit_mult * legend_grit_mult * boulder_grit_mult


func total_push_mult() -> float:
	return push_force_mult * legend_push_mult


func total_slip_severity() -> float:
	return slip_severity_mult * boulder_slip_mult


## Grit per second from helpers while you are away. Zero until your first
## Legend - the brief asks for full idle only after the first prestige, and
## this is where that is enforced.
func effective_idle_rate() -> float:
	if legend_count <= 0:
		return 0.0
	return idle_grit_rate


func grit_for_height(height: float) -> float:
	if height <= 0.0:
		return 0.0
	return floorf(pow(height, GRIT_HEIGHT_EXPONENT) * GRIT_PER_METRE * total_grit_mult())


## What clearing `milestone` hands over. Always at least 1 Grit: at 2 m the
## share works out to 0.7, and a milestone that pays nothing is worse than no
## milestone at all. Both the payout and the end-of-run deduction go through
## here so the two can never disagree.
func milestone_payout(milestone: float) -> float:
	return maxf(1.0, floorf(
		grit_for_height(milestone) * MILESTONE_GRIT_SHARE * milestone_grit_mult
	))


func _award(amount: float, world_position: Vector2) -> void:
	var rounded := floorf(amount)
	if rounded <= 0.0:
		return
	grit += rounded
	lifetime_grit += rounded
	EventBus.grit_awarded.emit(rounded, world_position)


func spend_grit(amount: float) -> bool:
	if grit >= amount:
		grit -= amount
		return true
	return false


## Grit per second from climbing, over the last minute and a half of play.
## Returns 0.0 until the climb has paid something.
func grit_per_second() -> float:
	while not _income.is_empty() \
			and _income[0].x < total_play_time - INCOME_WINDOW:
		_income.pop_front()
	if _income.is_empty():
		return 0.0
	var total := 0.0
	for entry: Vector2 in _income:
		total += entry.y
	return total / clampf(total_play_time, 5.0, INCOME_WINDOW)


## Seconds of play before `amount` Grit is affordable, or -1.0 when there is
## no income estimate yet. Used by the shop and the Stage 6 overlay.
func seconds_to_afford(amount: float) -> float:
	var missing := amount - grit
	if missing <= 0.0:
		return 0.0
	var rate := grit_per_second()
	if rate <= 0.0:
		return -1.0
	return missing / rate


func note_slip() -> void:
	lifetime_slips += 1


func power_cooldown_left(id: String) -> float:
	return float(power_cooldowns.get(id, 0.0))


# ------------------------------------------------------------------ counters

## Add to an open-ended counter. Creating it if it does not exist is
## deliberate: a counter is just a number that goes up, and requiring it to be
## declared somewhere first would be bookkeeping for its own sake.
func bump(counter: String, amount: float = 1.0) -> void:
	counters[counter] = counter_of(counter) + amount


func counter_of(counter: String) -> float:
	return float(counters.get(counter, 0.0))


# ----------------------------------------------------------------- stardust

func award_stardust(amount: int, world_position: Vector2 = Vector2.ZERO) -> void:
	if amount <= 0:
		return
	stardust += amount
	lifetime_stardust += amount
	EventBus.stardust_awarded.emit(amount, world_position)


func spend_stardust(amount: int) -> bool:
	if stardust >= amount:
		stardust -= amount
		return true
	return false


# ----------------------------------------------------------------- save / load

func to_dict() -> Dictionary:
	return {
		"grit": grit,
		"best_height": best_height,
		"total_runs": total_runs,
		"total_play_time": total_play_time,
		"lifetime_grit": lifetime_grit,
		"lifetime_slips": lifetime_slips,
		"lifetime_climbed": lifetime_climbed,
		"milestones_claimed": milestones_claimed,
		"legend_points": legend_points,
		"legend_count": legend_count,
		"camps_unlocked": camps_unlocked,
		"camp_selected": camp_selected,
		"boulder_id": boulder_id,
		"boulders_unlocked": boulders_unlocked,
		"stardust": stardust,
		"lifetime_stardust": lifetime_stardust,
		"counters": counters,
		# Dictionary keys survive a JSON round trip as strings, so the cache
		# list is written as a plain array of ints and rebuilt on load.
		"collected_caches": collected_caches.keys(),
		"summit_reached": summit_reached,
		"powers_unlocked": powers_unlocked,
		"power_cooldowns": power_cooldowns,
		"resume_altitude": peak_altitude() if run_active else resume_altitude,
		"resume_stamina": stamina_left if run_active else resume_stamina,
	}


func from_dict(data: Dictionary) -> void:
	grit = maxf(0.0, float(data.get("grit", 0.0)))
	best_height = maxf(0.0, float(data.get("best_height", 0.0)))
	total_runs = maxi(0, int(data.get("total_runs", 0)))
	total_play_time = maxf(0.0, float(data.get("total_play_time", 0.0)))
	lifetime_grit = maxf(0.0, float(data.get("lifetime_grit", 0.0)))
	lifetime_slips = maxi(0, int(data.get("lifetime_slips", 0)))
	lifetime_climbed = maxf(0.0, float(data.get("lifetime_climbed", 0.0)))
	milestones_claimed = clampi(
		int(data.get("milestones_claimed", 0)), 0, MILESTONES.size()
	)
	legend_points = maxi(0, int(data.get("legend_points", 0)))
	legend_count = maxi(0, int(data.get("legend_count", 0)))
	camps_unlocked = maxi(1, int(data.get("camps_unlocked", 1)))
	camp_selected = maxi(0, int(data.get("camp_selected", 0)))
	boulder_id = String(data.get("boulder_id", "granite"))

	boulders_unlocked.clear()
	var saved_boulders: Variant = data.get("boulders_unlocked", [])
	if typeof(saved_boulders) == TYPE_ARRAY:
		for entry: Variant in (saved_boulders as Array):
			boulders_unlocked.append(String(entry))
	if boulders_unlocked.is_empty():
		boulders_unlocked.append("granite")

	stardust = maxi(0, int(data.get("stardust", 0)))
	lifetime_stardust = maxi(0, int(data.get("lifetime_stardust", 0)))
	summit_reached = bool(data.get("summit_reached", false))
	resume_altitude = maxf(0.0, float(data.get("resume_altitude", 0.0)))
	resume_stamina = clampf(float(data.get("resume_stamina", 1.0)), 0.0, 1.0)
	_income.clear()

	powers_unlocked.clear()
	var saved_powers: Variant = data.get("powers_unlocked", [])
	if typeof(saved_powers) == TYPE_ARRAY:
		for entry: Variant in (saved_powers as Array):
			powers_unlocked.append(String(entry))
	power_cooldowns.clear()
	var saved_waits: Variant = data.get("power_cooldowns", {})
	if typeof(saved_waits) == TYPE_DICTIONARY:
		for key: Variant in (saved_waits as Dictionary):
			power_cooldowns[String(key)] = float((saved_waits as Dictionary)[key])

	counters.clear()
	var saved_counters: Variant = data.get("counters", {})
	if typeof(saved_counters) == TYPE_DICTIONARY:
		for key: Variant in (saved_counters as Dictionary):
			counters[String(key)] = float((saved_counters as Dictionary)[key])

	collected_caches.clear()
	var saved_caches: Variant = data.get("collected_caches", [])
	if typeof(saved_caches) == TYPE_ARRAY:
		for entry: Variant in (saved_caches as Array):
			collected_caches[int(entry)] = true


## Everything a prestige resets: the climb itself, but not who you have become.
## Called by Prestige.become_legend() and by reset_meta().
func reset_climb() -> void:
	grit = 0.0
	best_height = 0.0
	milestones_claimed = 0
	camps_unlocked = 1
	camp_selected = 0
	_income.clear()
	run_active = false
	run_grit = 0.0
	at_summit = false
	_paid_height = 0.0
	resume_altitude = 0.0
	resume_stamina = 1.0
	current_height = 0.0
	run_peak_height = 0.0
	run_time = 0.0
	run_start_altitude = 0.0
	summit_reached = false
	# A fresh ascent gets fresh caches to find. Keeping them collected would
	# mean a Legend never saw another one.
	collected_caches.clear()


## Wipe everything, including Legend. For "New Game" and for tests - prestige
## uses reset_climb() instead.
func reset_meta() -> void:
	reset_climb()
	total_runs = 0
	total_play_time = 0.0
	lifetime_grit = 0.0
	lifetime_slips = 0
	lifetime_climbed = 0.0
	stardust = 0
	lifetime_stardust = 0
	counters.clear()
	powers_unlocked.clear()
	power_cooldowns.clear()
	legend_points = 0
	legend_count = 0
	legend_grit_mult = 1.0
	legend_push_mult = 1.0
	boulder_id = "granite"
	boulders_unlocked = ["granite"]
	boulder_grit_mult = 1.0
	boulder_slip_mult = 1.0
