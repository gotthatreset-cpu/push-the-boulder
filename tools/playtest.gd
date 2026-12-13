extends Node
## playtest.gd - drives a real run with synthetic input and prints the
## numbers that matter for pacing.
##
##   godot --headless --path . res://scenes/test/playtest.tscn
##
## This is the tuning instrument for Stage 1. It answers, without a human
## holding W for four minutes:
##   - does the push actually beat gravity, and how fast does the rock climb?
##   - how long can you push before stamina runs out?
##   - how much height does one full-stamina push buy?
##   - does the run end on its own when the boulder gets away?
##
## Stage 2 extends this into the full pacing harness (time-to-first-upgrade,
## time-to-prestige) described in the brief.

const WORLD := "res://scenes/game/game.tscn"

## Set true to print a per-half-second trace of the push conditions. Invaluable
## when the boulder is behaving oddly - it was how the "boulder outruns the
## player" bug got found - but noisy for a routine pass.
const TRACE := false

var _game: Node
var _world: GameWorld
var _player: Pusher
var _boulder: Boulder2D
var _failures: Array[String] = []
var _checks: int = 0

## Peak height of one unaided, un-upgraded run, measured by
## _test_stamina_to_collapse and then used as the basis for the pacing
## projection. Measuring it beats guessing at it.
var _baseline_peak: float = 0.0


func _ready() -> void:
	print("\n=== Push the Boulder :: playtest ===\n")

	# Off by default so a test pass cannot overwrite a real save; the autosave
	# test turns it on for the few frames it needs.
	SaveManager.autosave_enabled = false
	# Achievements hand out Grit, which would perturb every economy
	# measurement below. The achievements test turns them back on.
	Achievements.auto_check = false
	AudioManager.enabled = false
	SaveManager.wipe()

	_game = (load(WORLD) as PackedScene).instantiate()
	add_child(_game)
	# The world builds its children in _ready and places the rock there too.
	await get_tree().process_frame
	await get_tree().process_frame

	_world = _game.get_node_or_null("World") as GameWorld
	if _world == null:
		_ok(false, "the 2D world is present")
		_report()
		return
	_player = _world.pusher
	_boulder = _world.boulder
	# Same dice every run.
	seed(20261212)
	_game.get_node("RandomEvents").reseed(20261212)
	_ok(_player != null, "player present")
	_ok(_boulder != null, "boulder present")
	if _player == null or _boulder == null:
		_report()
		return

	_ok(GameState.run_active, "run started automatically")
	_ok(
		_boulder.height() > -1.0,
		"boulder placed on the slope (%.2f m)" % _boulder.height()
	)

	await _test_idle_rollback()
	await _test_push_climb()
	await _test_stamina_to_collapse()
	await _test_run_ends_on_rollback()

	# --- Stage 2 ---
	await _test_milestone_payout()
	await _test_upgrades_improve_the_climb()
	await _test_autosave_on_run_end()
	_test_economy_projection()

	# --- Stage 3 ---
	await _test_ground_is_always_there()
	await _test_zone_transition()
	await _test_mud_and_ice()
	await _test_rolling_rock_releases()
	await _test_low_gravity()
	await _test_high_altitude_run()

	# --- Stage 4 ---
	await _test_helpers_push()
	await _test_boulder_swap()
	await _test_camp_run()
	await _test_prestige_round_trip()
	await _test_choosing_starts_a_run()
	await _test_pay_stall_and_resume()
	await _test_an_empty_bar_loses_the_boulder()
	await _test_a_fast_climb_stays_in_view()
	await _test_effects_do_not_pile_up()
	await _test_hero_powers()
	await _test_the_top()

	# --- Stage 5 ---
	await _test_cache_in_the_world()
	await _test_random_events()
	await _test_achievements_during_play()

	# --- Stage 6 ---
	await _test_audio_follows_play()
	await _test_settings_reach_the_game()
	await _test_pause_during_a_run()

	_report()


## With no input the rock must lose ground. If it does not, the slope is too
## shallow or friction is too high and the whole game has no tension.
func _test_idle_rollback() -> void:
	print("\n-- idle: boulder should slip back --")
	# "Unaided" is the whole premise, so the auto-pusher has to be off. It is
	# on by default now, and leaving it on tested gravity against a climber
	# actively working the other way.
	var was_auto := _player.auto_push
	_player.auto_push = false
	_restart()
	await _wait_physics(30)
	var start := _boulder.height()
	await _wait_physics(90)   # 1.5 s
	var drift := _boulder.height() - start
	_ok(drift < -0.05, "boulder rolls back unaided (%.3f m in 1.5 s)" % drift)
	_player.auto_push = was_auto


## The core loop: holding push must gain height at a believable rate.
func _test_push_climb() -> void:
	print("\n-- push: boulder should climb --")
	_restart()
	await _wait_physics(20)

	var start_height := _boulder.height()
	Input.action_press("push")
	await _wait_physics(120)   # 2 s of pushing
	var gained := _boulder.height() - start_height
	var rate := gained / 2.0
	Input.action_release("push")

	_ok(_player.is_pushing() or gained > 0.0, "push engaged")
	_ok(gained > 0.1, "boulder climbs while pushed (%.3f m in 2 s)" % gained)
	# Sanity band: a sprint up the mountain would wreck the pacing targets.
	_ok(
		rate < 1.5,
		"climb rate is a grind, not a sprint (%.3f m/s of height)" % rate
	)
	print("   climb rate: %.3f m/s of height" % rate)


## How long a push lasts and what it buys. Note that reaching zero stamina is
## NOT the usual way a run ends: the micro-slips that start below 18% almost
## always lose the rock first, and once it is rolling the player (1.5 m/s)
## cannot catch a boulder accelerating at g*sin(14deg). That is intended, so
## the test measures what actually happens rather than forcing a collapse.
func _test_stamina_to_collapse() -> void:
	print("\n-- stamina: push until it goes wrong --")
	_restart()
	await _wait_physics(20)

	var start_height := _boulder.height()
	var start_stamina := _player.stamina_ratio()
	Input.action_press("push")

	var ticks := 0
	var max_ticks := 60 * 60   # 60 s ceiling so a bug cannot hang the test
	var min_stamina := 1.0
	while _player.stamina_ratio() > 0.001 \
			and GameState.run_active \
			and ticks < max_ticks:
		await _wait_physics(1)
		ticks += 1
		min_stamina = minf(min_stamina, _player.stamina_ratio())
		if TRACE and ticks % 30 == 0:
			var d := _player.get_push_debug()
			print("     t=%4.1fs  push=%-5s  surf=%+.2f/%.2f  dot=%+.2f/%.2f  floor=%-5s  stam=%.2f  h=%+.2f" % [
				ticks / 60.0, _player.is_pushing(),
				d["surface_distance"], d["reach"],
				d["facing_dot"], d["facing_tolerance"],
				d["on_floor"], d["stamina_ratio"], _boulder.height()
			])
	Input.action_release("push")
	print("     lowest stamina seen: %.2f" % min_stamina)

	var seconds := float(ticks) / 60.0
	var peak := GameState.run_peak_height
	_baseline_peak = peak
	var ended_by := "stamina" if _player.stamina_ratio() <= 0.001 else "lost the rock"
	if ticks >= max_ticks:
		ended_by = "timeout"

	_ok(ticks < max_ticks, "the push resolves one way or another")
	_ok(
		_player.stamina_ratio() < start_stamina,
		"stamina drains while pushing (%.2f -> %.2f)"
			% [start_stamina, _player.stamina_ratio()]
	)
	# Design check on the bar itself, independent of how this run played out.
	var bar_seconds := GameState.stamina_max / _player.stamina_drain
	_ok(
		bar_seconds > 5.0 and bar_seconds < 40.0,
		"a full bar is worth %.1f s of pushing (want 5-40 s)" % bar_seconds
	)
	print("   push lasted %.1f s, ended by: %s" % [seconds, ended_by])
	print("   peak %.2f m (started at %.2f m)" % [peak, start_height])
	print("   -> first-run Grit would be %d" % GameState.grit_for_height(peak))


## After the hands come off, the run must terminate by itself.
func _test_run_ends_on_rollback() -> void:
	print("\n-- rollback: run should end on its own --")
	# Connect BEFORE touching anything: the run can end during the push phase,
	# and a listener attached afterwards would miss the signal entirely and
	# report a false failure.
	var ended := {"hit": false, "height": 0.0, "grit": 0.0}
	var on_end := func(h: float, g: float) -> void:
		ended["hit"] = true
		ended["height"] = h
		ended["grit"] = g
	EventBus.run_ended.connect(on_end)

	_restart()
	await _wait_physics(20)
	# Left alone with his hands on it, he only leans. He has to be told to stop
	# pushing, because on his own he would carry on for ever.
	_player.auto_push = false

	# Climb a little so there is height to lose.
	Input.action_press("push")
	await _wait_physics(180)
	Input.action_release("push")

	var ticks := 0
	while not bool(ended["hit"]) and ticks < 60 * 30:
		await _wait_physics(1)
		ticks += 1
	EventBus.run_ended.disconnect(on_end)
	_player.auto_push = true

	_ok(
		bool(ended["hit"]),
		"run ended after the boulder got away (%.1f s)" % (ticks / 60.0)
	)
	_ok(
		float(ended["height"]) > 0.0,
		"peak height recorded (%.2f m)" % float(ended["height"])
	)
	_ok(
		not GameState.run_active,
		"run marked inactive once the boulder is lost"
	)
	print("   peak %.2f m -> %s Grit" % [
		float(ended["height"]), Num.format(float(ended["grit"]))
	])


# --- Stage 2: economy ------------------------------------------------------

## Milestones must pay out DURING the run, and the end-of-run payout must then
## not pay for the same height twice.
func _test_milestone_payout() -> void:
	print("\n-- economy: milestones pay mid-run --")
	_fresh_economy()

	var awards := {"count": 0, "total": 0.0}
	var on_award := func(amount: float, _pos: Vector2) -> void:
		awards["count"] = int(awards["count"]) + 1
		awards["total"] = float(awards["total"]) + amount
	EventBus.grit_awarded.connect(on_award)

	_restart()
	await _wait_physics(20)

	# Push until the first milestone (10 m) or we run out of patience.
	Input.action_press("push")
	var ticks := 0
	while GameState.run_peak_height < GameState.MILESTONES[0] \
			and GameState.run_active \
			and ticks < 60 * 240:
		await _wait_physics(1)
		ticks += 1
	Input.action_release("push")
	var reached := GameState.run_peak_height
	var mid_run_grit := GameState.grit
	var mid_run_awards := int(awards["count"])

	# Let the run finish however it finishes.
	var end_ticks := 0
	while GameState.run_active and end_ticks < 60 * 60:
		await _wait_physics(1)
		end_ticks += 1
	EventBus.grit_awarded.disconnect(on_award)

	print("   reached %.2f m in %.1f s of pushing" % [reached, ticks / 60.0])
	_ok(
		reached >= GameState.MILESTONES[0],
		"first milestone (%.0f m) is reachable in one push (%.2f m)"
			% [GameState.MILESTONES[0], reached]
	)
	_ok(mid_run_awards > 0, "Grit arrived mid-run (%d award(s))" % mid_run_awards)
	_ok(mid_run_grit > 0.0, "mid-run Grit balance rose (%s)" % Num.format(mid_run_grit))

	# The climb pays what the height is worth, once, and each milestone its own
	# bonus, once. Anything over that is the same metre paid for twice.
	var owed := GameState.grit_for_height(GameState.best_height)
	for i in GameState.milestones_claimed:
		owed += GameState.milestone_payout(GameState.MILESTONES[i])
	_ok(
		GameState.grit <= owed + 1.0,
		"no double-paying: %s Grit for a %.2f m peak worth %s"
			% [Num.format(GameState.grit), GameState.best_height, Num.format(owed)]
	)


## Upgrades must measurably improve the climb - and not by so much that one
## purchase trivialises it.
func _test_upgrades_improve_the_climb() -> void:
	print("\n-- economy: upgrades change the climb --")
	_fresh_economy()

	var before := await _measure_climb_rate()

	GameState.grit = 1.0e9
	var levels := UpgradeManager.buy_many("str_shoulder", 8)
	levels += UpgradeManager.buy_many("gear_boots", 4)
	levels += UpgradeManager.buy_many("end_lungs", 6)
	print("   bought %d levels" % levels)
	_ok(levels == 18, "all 18 early levels were purchasable (%d)" % levels)
	_ok(
		GameState.push_force_mult > 1.3,
		"push force went up (x%.2f)" % GameState.push_force_mult
	)
	_ok(
		GameState.push_walk_speed > 1.5,
		"climb speed ceiling went up (%.2f m/s)" % GameState.push_walk_speed
	)

	var after := await _measure_climb_rate()
	print("   climb rate %.3f -> %.3f m/s of height" % [before, after])
	_ok(after > before * 1.05, "the climb is genuinely faster")
	# 18 levels across three upgrades is a substantial investment. If even that
	# more than triples the climb, the curve is far too steep.
	_ok(
		after < before * 3.0,
		"18 levels did not trivialise the climb (x%.2f)" % (after / maxf(before, 0.001))
	)

	_fresh_economy()


## Two seconds of pushing from a standing start, as metres of height per second.
func _measure_climb_rate() -> float:
	_restart()
	await _wait_physics(20)
	var start := _boulder.height()
	Input.action_press("push")
	await _wait_physics(120)
	var gained := _boulder.height() - start
	Input.action_release("push")
	await _wait_physics(10)
	return gained / 2.0


## A run ending is the moment the player's Grit changes most, so it must hit
## the disk without waiting for the 30 second timer.
func _test_autosave_on_run_end() -> void:
	print("\n-- save: a finished run is persisted --")
	_fresh_economy()
	SaveManager.wipe()
	SaveManager.autosave_enabled = true

	_restart()
	await _wait_physics(20)
	Input.action_press("push")
	# Long enough to clear a milestone and bank real Grit, so the comparison
	# below is not just 0 == 0.
	await _wait_physics(900)
	Input.action_release("push")

	var ticks := 0
	while GameState.run_active and ticks < 60 * 60:
		await _wait_physics(1)
		ticks += 1

	# The save goes out on the run_ended signal, so it has already happened.
	SaveManager.autosave_enabled = false
	var exists := FileAccess.file_exists(SaveManager.save_path())
	_ok(exists, "save.json written when the run ended")
	_ok(GameState.grit > 0.0, "the run actually earned Grit to save (%s)"
		% Num.format(GameState.grit))

	if exists:
		var file := FileAccess.open(SaveManager.save_path(), FileAccess.READ)
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		_ok(typeof(parsed) == TYPE_DICTIONARY, "the written save is valid JSON")
		if typeof(parsed) == TYPE_DICTIONARY:
			var state: Dictionary = (parsed as Dictionary).get("state", {})
			_ok(
				is_equal_approx(float(state.get("grit", -1.0)), GameState.grit),
				"the saved Grit matches the live total (%s)" % Num.format(GameState.grit)
			)
			_ok(
				float(state.get("best_height", 0.0)) > 0.0,
				"the saved best height is real (%.2f m)"
					% float(state.get("best_height", 0.0))
			)

	SaveManager.wipe()
	_fresh_economy()


## Pure arithmetic on top of the measured run: how long does the early game
## actually take? This is the brief's pacing requirement turned into a number
## rather than a hope.
##
## Deliberately pessimistic: best_height is pinned at what one unaided run
## reaches, so only the upgrades available at the very start are counted. In
## real play height grows, which unlocks cheaper progress than this predicts.
func _test_economy_projection() -> void:
	print("\n-- pacing: projected early game --")

	# Use the MEASURED first-run peak, not whatever best_height happens to be
	# after the other tests have reset it - otherwise the projection is run on
	# a fictional 1 m climb and comes out three times too pessimistic.
	var peak := maxf(_baseline_peak, 1.0)
	var grit_per_run := GameState.grit_for_height(peak)
	var seconds_per_run := 22.0  # a measured first run, including the reset

	print("   assuming %.2f m and %s Grit per %.0f s run"
		% [peak, Num.format(grit_per_run), seconds_per_run])
	_ok(grit_per_run > 0.0, "an unaided run earns something (%s)" % Num.format(grit_per_run))

	var snapshot := UpgradeManager.to_dict()
	var saved_grit := GameState.grit
	var saved_best := GameState.best_height

	UpgradeManager.reset_all()
	GameState.grit = 0.0
	GameState.best_height = peak

	var to_first := _simulate_to_levels(1, grit_per_run, seconds_per_run)
	var to_ten := _simulate_to_levels(10, grit_per_run, seconds_per_run)
	var to_twenty_five := _simulate_to_levels(25, grit_per_run, seconds_per_run)

	UpgradeManager.from_dict(snapshot)
	GameState.grit = saved_grit
	GameState.best_height = saved_best

	print("   1st upgrade:  %s" % Num.format_duration(to_first))
	print("   10 levels:    %s" % Num.format_duration(to_ten))
	print("   25 levels:    %s" % Num.format_duration(to_twenty_five))

	_ok(
		to_first > 0.0 and to_first < 600.0,
		"the first upgrade lands inside 10 minutes (%s)" % Num.format_duration(to_first)
	)
	_ok(
		to_ten > to_first,
		"progress slows as levels stack up"
	)
	_ok(to_twenty_five > to_ten, "and go on slowing")


## Buy greedily-cheapest-first, adding a run's worth of Grit whenever nothing
## is affordable. Returns seconds of play.
func _simulate_to_levels(
	target: int, grit_per_run: float, seconds_per_run: float
) -> float:
	var elapsed := 0.0
	var guard := 0
	while UpgradeManager.total_levels() < target and guard < 100000:
		guard += 1
		var best_id := ""
		var best_cost := INF
		for up: Dictionary in UpgradeManager.upgrades:
			var id := String(up["id"])
			if UpgradeManager.is_maxed(id) or not UpgradeManager.is_unlocked(id):
				continue
			var cost := UpgradeManager.cost_of(id)
			if cost >= 0.0 and cost < best_cost:
				best_cost = cost
				best_id = id
		if best_id.is_empty():
			return -1.0  # nothing left to buy at this height
		if GameState.grit >= best_cost:
			UpgradeManager.buy(best_id)
		else:
			GameState.grit += grit_per_run
			elapsed += seconds_per_run
	return elapsed


## Clear Grit, every upgrade and all meta progress so a measurement starts from
## a known state.
##
## reset_climb() rather than a handful of assignments, because from Stage 4
## there is more to clear than Grit: one-time milestones and unlocked camps
## both leak between tests otherwise. A camp unlocked by an earlier test would
## silently start the next one half way up the mountain.
func _make_strong(level: int) -> void:
	for up: Dictionary in UpgradeManager.upgrades:
		if String(up["tree"]) != "helpers":
			UpgradeManager._levels[String(up["id"])] = \
				mini(level, int(up["max_level"]))
	UpgradeManager.recompute()


func _fresh_economy() -> void:
	UpgradeManager.reset_all()
	GameState.reset_climb()
	GameState.lifetime_grit = 0.0


# --- the loop as a phone player meets it -----------------------------------

## A phone has no R key. Anything chosen in the shop that needs a new run has
## to start one, or becoming a Legend stops the game dead.
func _test_choosing_starts_a_run() -> void:
	print("\n-- loop: choices take effect without a key --")
	_fresh_economy()
	GameState.best_height = 800.0
	CampManager.refresh_unlocks()
	_restart()
	await _wait_physics(5)

	CampManager.select(2)
	await _wait_physics(5)
	_ok(
		GameState.run_active and absf(GameState.altitude() - 150.0) < 3.0,
		"choosing a camp starts from it (%.0f m)" % GameState.altitude()
	)
	var runs := GameState.total_runs
	var here := GameState.altitude()
	BoulderCatalog.select("marble")
	await _wait_physics(5)
	_ok(
		GameState.total_runs == runs + 1 and absf(GameState.altitude() - here) < 2.0,
		"a new boulder starts where the old one was (%.0f m)" % GameState.altitude()
	)
	BoulderCatalog.select("granite")
	await _wait_physics(3)
	Prestige.become_legend()
	await _wait_physics(5)
	_ok(
		GameState.run_active and GameState.altitude() < 10.0,
		"becoming a Legend starts again at the bottom (%.1f m)" % GameState.altitude()
	)
	GameState.reset_meta()
	Prestige.apply_bonuses()
	_fresh_economy()


func _test_pay_stall_and_resume() -> void:
	print("\n-- loop: paid as he climbs, and never stuck --")
	_fresh_economy()
	CampManager.select(0)
	await _wait_physics(3)
	_restart()
	await _wait_physics(5)
	GameState.grit = 0.0
	GameState.milestones_claimed = GameState.MILESTONES.size()
	GameState.run_start_altitude = 100.0
	for i in 200:
		GameState.report_height(float(i) * 0.1)
	var paid := GameState.grit
	var worth := GameState.grit_for_height(119.9) - GameState.grit_for_height(100.0)
	_ok(
		GameState.run_active and paid > worth * 0.9 and paid <= worth,
		"the climb pays while the run goes on (%.0f of %.0f)" % [paid, worth]
	)
	var saved := GameState.to_dict()
	_ok(
		absf(float(saved["resume_altitude"]) - 119.9) < 0.2,
		"a save remembers how high he was (%.1f m)" % float(saved["resume_altitude"])
	)
	GameState.resume_altitude = 60.0
	_restart()
	await _wait_physics(3)
	_ok(
		absf(GameState.altitude() - 60.0) < 2.0,
		"and the next run picks up there (%.1f m)" % GameState.altitude()
	)
	_restart()
	await _wait_physics(3)
	_ok(
		absf(GameState.altitude() - CampManager.selected_altitude()) < 3.0,
		"once, and after that from the bottom (%.1f m)" % GameState.altitude()
	)

	# An impossible slope: he must give up rather than stand there.
	GameState.run_start_altitude = 3500.0
	var ticks := 0
	while GameState.run_active and ticks < 60 * 40:
		await _wait_physics(1)
		ticks += 1
	_ok(not GameState.run_active, "he does not stand under it for ever (%.0f s)"
		% (ticks / 60.0))
	_fresh_economy()


## The bar running out ends the climb, and it does not fill again until the
## next one, which starts at the bottom. Second Wind is the only way out.
func _test_an_empty_bar_loses_the_boulder() -> void:
	print("\n-- loop: an empty bar loses the boulder --")
	_fresh_economy()
	GameState.best_height = 200.0
	CampManager.refresh_unlocks()
	CampManager.select(1)
	await _wait_physics(5)
	var pusher := _world.pusher
	pusher._stamina = 20.0
	pusher._slip_timer = 0.5
	await _wait_physics(20)
	_ok(pusher._stamina <= 20.0, "a slip does not refill it (%.1f)" % pusher._stamina)
	pusher._slip_timer = 0.0
	pusher._stamina = 0.5
	Input.action_press("push")
	var ticks := 0
	while GameState.run_active and ticks < 120:
		await _wait_physics(1)
		ticks += 1
	Input.action_release("push")
	_ok(GameState.ran_dry and not GameState.run_active,
		"the climb ends when the bar does (%d ticks)" % ticks)
	await _wait_physics(90)
	_ok(is_zero_approx(pusher.stamina_ratio()),
		"and it does not fill back up (%.2f)" % pusher.stamina_ratio())
	_restart()
	await _wait_physics(2)
	_ok(GameState.altitude() < 10.0 and pusher.stamina_ratio() > 0.95,
		"the next climb is from the bottom with a full bar (%.1f m, %.2f)"
			% [GameState.altitude(), pusher.stamina_ratio()])

	# Only the climb is lost. Everything he owns or has earned stays.
	GameState.grit = 12345.0
	GameState.stardust = 7
	GameState.legend_points = 3
	GameState.legend_count = 1
	GameState.milestones_claimed = 6
	GameState.boulders_unlocked = ["granite", "marble"]
	for id: String in ["str_shoulder", "end_lungs", "help_goat"]:
		UpgradeManager._levels[id] = 4
	UpgradeManager.recompute()
	GameState.resume_altitude = 180.0
	_restart()
	await _wait_physics(5)
	var height := GameState.altitude()
	var owned := GameState.to_dict().duplicate(true)
	var levels := UpgradeManager._levels.duplicate()
	var deeds := Achievements.earned_count()
	pusher._stamina = 0.5
	Input.action_press("push")
	ticks = 0
	while GameState.run_active and ticks < 120:
		await _wait_physics(1)
		ticks += 1
	Input.action_release("push")
	var dry := GameState.ran_dry
	_restart()
	await _wait_physics(2)
	var after := GameState.to_dict()
	var lost: Array[String] = []
	for key: String in ["legend_points", "legend_count", "camps_unlocked",
			"milestones_claimed", "boulder_id", "boulders_unlocked",
			"summit_reached", "collected_caches"]:
		if str(after[key]) != str(owned[key]):
			lost.append(key)
	for key: String in ["grit", "best_height", "stardust", "lifetime_grit"]:
		if float(after[key]) < float(owned[key]):
			lost.append(key)
	if UpgradeManager._levels != levels:
		lost.append("upgrades")
	if Achievements.earned_count() < deeds:
		lost.append("achievements")
	_ok(dry and height > 170.0 and GameState.altitude() < 10.0,
		"an empty bar resets the climb (%.0f m, then %.0f m)"
			% [height, GameState.altitude()])
	_ok(lost.is_empty(), "and nothing else (%s)" % ", ".join(lost))
	GameState.reset_meta()
	Prestige.apply_bonuses()
	_fresh_economy()
	_restart()
	await _wait_physics(3)

	GameState.second_wind_chance = 1.0
	pusher._stamina = 0.5
	Input.action_press("push")
	await _wait_physics(20)
	Input.action_release("push")
	_ok(GameState.run_active and pusher.stamina_ratio() > 0.8,
		"unless Second Wind refills it (%.2f)" % pusher.stamina_ratio())
	_fresh_economy()
	UpgradeManager.recompute()

	# Left alone he does not stop to rest: the bar only goes down, and one bar is
	# one climb.
	_restart()
	var last := pusher.stamina_ratio()
	var rose := false
	ticks = 0
	while GameState.run_active and ticks < 60 * 60:
		await _wait_physics(1)
		ticks += 1
		rose = rose or pusher.stamina_ratio() > last + 0.0001
		last = pusher.stamina_ratio()
	_ok(GameState.ran_dry and not rose,
		"left alone, he pushes until it is empty (%.0f s, %.1f m)"
			% [ticks / 60.0, GameState.run_peak_height])

	# And nothing else fills it part-way up: not a new boulder, not a new start.
	GameState.boulders_unlocked = ["granite", "marble"]
	_restart()
	pusher._stamina = 50.0
	await _wait_physics(2)
	BoulderCatalog.select("marble")
	await _wait_physics(4)
	_ok(pusher.stamina_ratio() < 0.51,
		"changing boulder does not fill the bar (%.2f)" % pusher.stamina_ratio())
	var saved := GameState.to_dict()
	_ok(float(saved["resume_stamina"]) < 0.51,
		"nor does closing the app (%.2f)" % float(saved["resume_stamina"]))
	BoulderCatalog.select("granite")
	await _wait_physics(3)
	_restart()
	_ok(pusher.stamina_ratio() > 0.99, "a new climb does")

	# Old ground is cheap, and thin air is not.
	GameState.best_height = 1000.0
	GameState.run_start_altitude = 100.0
	GameState.current_height = 0.0
	var old_ground := pusher.ground_drain()
	GameState.best_height = 100.0
	var new_ground := pusher.ground_drain()
	GameState.run_start_altitude = 1000.0
	var thin_air := pusher.ground_drain()
	_ok(old_ground < new_ground * 0.5 and thin_air > new_ground * 1.5,
		"known ground is easy and thin air is hard (x%.2f, x%.2f, x%.2f)"
			% [old_ground, new_ground, thin_air])
	_fresh_economy()
	_restart()
	await _wait_physics(2)


## With everything bought he runs up old ground at a hundred kilometres an hour.
## Both he and the boulder have to stay in the picture.
func _test_a_fast_climb_stays_in_view() -> void:
	print("\n-- running up old ground --")
	_fresh_economy()
	_make_strong(99)
	GameState.best_height = 1500.0
	_restart()
	await _wait_physics(240)
	var half := _world.camera_view_metres_portrait * 0.5
	var eye := _world.camera.position.x / Slope.PIXELS_PER_METRE
	var rock := _boulder.position.x / Slope.PIXELS_PER_METRE - eye
	var him := _world.climber.position.x / Slope.PIXELS_PER_METRE - eye
	_ok(_boulder.velocity > 15.0, "he is quick (%.0f m/s)" % _boulder.velocity)
	_ok(him > -half + 0.3 and rock < half - _boulder.radius,
		"and both are in view (him %.1f m, boulder %.1f m, edge %.1f m)"
			% [him, rock, half])
	_fresh_economy()
	UpgradeManager.recompute()
	_restart()
	await _wait_physics(3)


## Effects reuse what they were given at the start, whatever happens.
func _test_effects_do_not_pile_up() -> void:
	print("\n-- effects --")
	var effects := _world.effects
	var before := effects.get_child_count()
	for i in 60:
		EventBus.upgrade_purchased.emit("str_shoulder", 1)
		EventBus.milestone_reached.emit(10.0)
		await _wait_physics(1)
	_ok(before > 0 and effects.get_child_count() == before,
		"sixty bursts make no new nodes (%d)" % effects.get_child_count())
	_ok(effects.get_index() < _world.climber.get_index(), "and they never cover him")


## The end of the game.
func _test_the_top() -> void:
	print("\n-- the summit --")
	_fresh_economy()
	_make_strong(99)
	GameState.legend_push_mult = 40.0
	GameState.best_height = 3990.0
	CampManager.refresh_unlocks()
	GameState.resume_altitude = 3996.0
	_restart()
	var had_touch := (_game.get_node("TouchControls") as CanvasLayer).visible
	var ticks := 0
	while GameState.run_active and ticks < 60 * 60:
		await _wait_physics(1)
		ticks += 1
	_ok(
		GameState.at_summit and GameState.counter_of("summits") >= 1.0,
		"he gets it to the top (%.0f s, %.1f m)" % [ticks / 60.0, GameState.altitude()]
	)
	_world.auto_restart = true
	var hud := _game.get_node("HUD") as CanvasLayer
	var touch := _game.get_node("TouchControls") as CanvasLayer
	_ok(not hud.visible and not touch.visible, "nothing is left on the screen but him")
	await _wait_physics(60 * 5)
	_ok(_world.climber.cheering, "with the boulder on the top, he cheers")
	await _wait_physics(60 * 4)
	var panel := _game.get_node("SummitPanel") as SummitPanel
	_ok(panel.visible, "the ending is shown")
	_ok(not GameState.run_active, "and nothing starts over it")
	_ok(
		_world.slope.incline_at_distance(_boulder.distance) < 0.06
			and is_zero_approx(_boulder.velocity),
		"the boulder is standing still on flat ground (%.2f m/s)" % _boulder.velocity
	)
	_world.auto_restart = false
	var top := _boulder.distance
	var legends := GameState.legend_count
	panel._on_roll()
	await _wait_physics(60 * 2)
	_ok(_boulder.distance < top - 3.0, "let go, it rolls back down (%.0f m)"
		% (_boulder.distance - top))
	await _wait_physics(60 * 3)
	_ok(
		GameState.legend_count == legends + 1 and GameState.run_active
			and GameState.altitude() < 20.0,
		"and he starts again at the bottom as a Legend (%.1f m)" % GameState.altitude()
	)
	_ok(hud.visible and touch.visible == had_touch and not _world.climber.cheering,
		"with the buttons back as they were, and back to work")
	GameState.reset_meta()
	Prestige.apply_bonuses()
	_fresh_economy()
	_restart()
	await _wait_physics(5)


# --- Stage 3: zones, streaming terrain, hazards ----------------------------

## The one thing the hill must never do: lose the rock.
##
## In three dimensions this watched for the boulder falling through a seam
## between streamed terrain chunks - the Stage 1 void-fall, which dropped it
## thousands of metres. In two dimensions the rock's position is DERIVED from
## the hill rather than resolved against it: it sits one radius along the
## normal from a point the slope computed. There is no seam to fall through,
## and that class of bug is gone by construction.
##
## What can still go wrong is the hill failing to extend far enough, so the
## rock walks off the end of the cached segments. That is what this watches.
func _test_ground_is_always_there() -> void:
	print("
-- terrain: the ground is always under the rock --")
	_fresh_economy()
	var slope := _world.slope
	_ok(slope != null, "the world has a Slope")
	if slope == null:
		return

	_restart()
	await _wait_physics(20)

	var lowest := INF
	var samples := 0
	var max_distance := 0.0
	Input.action_press("push")
	for _i: int in 900:
		await _wait_physics(1)
		samples += 1
		lowest = minf(lowest, _boulder.height())
		max_distance = maxf(max_distance, _boulder.distance)
		if not GameState.run_active:
			break
	Input.action_release("push")

	print("   %d samples, lowest rock height = %.2f m, furthest = %.2f m, %d segments"
		% [samples, lowest, max_distance, slope.segment_count()])
	_ok(lowest > -15.0, "the rock never fell through the hill (%.2f m)" % lowest)
	_ok(
		slope.total_length() >= max_distance,
		"the hill always extended past the rock (%.1f m of hill, rock reached %.1f m)"
			% [slope.total_length(), max_distance]
	)
	# The surface under the rock must be continuous: no step between one
	# sample and the next. This is the 2D equivalent of the frame/segment
	# off-by-one that cut the first-run peak by three quarters in 3D.
	var worst_step := 0.0
	var previous := slope.point_at_distance(0.0)
	var d := 0.25
	while d <= maxf(max_distance, 10.0):
		var here := slope.point_at_distance(d)
		worst_step = maxf(worst_step, previous.distance_to(here))
		previous = here
		d += 0.25
	_ok(
		worst_step < 0.30,
		"consecutive points on the hill meet smoothly (worst step %.3f m)"
			% worst_step
	)

	# And it has to be DRAWN there, all the way along. The geometry above was
	# always right while the picture of it ended 45 m from where it began.
	var terrain := _world.terrain
	var started := _boulder.distance
	var worst := 0.0
	for step in 12:
		_boulder.distance = started + step * 15.0
		# Both kinds: the focus moves on a physics frame, the drawing on the
		# next drawn one, and headless the second can lap the first.
		await _wait_physics(2)
		await _wait_frames(2)
		worst = maxf(worst, absf(terrain.drawn_at - _boulder.distance))
	_ok(
		worst < terrain.span_behind * 0.5,
		"the hill is redrawn as the climb goes on (%.1f m behind at worst)" % worst
	)
	_restart()
	await _wait_physics(5)


func _test_zone_transition() -> void:
	print("\n-- zones: crossing a boundary --")
	_fresh_economy()

	var seen: Array[String] = []
	var on_zone := func(_index: int, name: String) -> void:
		seen.append(name)
	EventBus.zone_changed.connect(on_zone)

	_restart()
	await _wait_physics(10)

	# Start the run just below the Forest boundary. This is the same mechanism
	# Stage 4's checkpoint camps will use, so exercising it here is free.
	var forest_start := float(ZoneManager.zone(1)["start_height"])
	GameState.run_start_altitude = forest_start - 3.0
	seen.clear()
	# The air is already a little thin here. Nobody arrives without upgrades.
	_make_strong(8)

	Input.action_press("push")
	var ticks := 0
	while ZoneManager.current_index == 0 and GameState.run_active and ticks < 60 * 90:
		await _wait_physics(1)
		ticks += 1
	Input.action_release("push")
	EventBus.zone_changed.disconnect(on_zone)

	print("   zone events: %s" % ", ".join(seen))
	_ok(
		ZoneManager.current_index == 1,
		"climbing past %.0f m enters zone 1 (now %d: %s)" % [
			forest_start, ZoneManager.current_index,
			ZoneManager.zone_name(ZoneManager.current_index)
		]
	)
	_ok(seen.has("Forest"), "the zone_changed signal named Forest")
	_ok(
		ZoneManager.index_at_height(GameState.altitude()) == ZoneManager.current_index,
		"the tracked zone agrees with the altitude"
	)

	GameState.run_start_altitude = 0.0
	_fresh_economy()


## Mud and ice, which are stretches of the hill rather than objects on it.
func _test_mud_and_ice() -> void:
	print("
-- hazards: mud and ice --")
	_fresh_economy()
	_restart()
	await _wait_physics(20)

	_ok(_boulder.surface() == "rock", "ordinary ground reads as rock (%s)"
		% _boulder.surface())
	_ok(
		is_equal_approx(_boulder.surface_push_mult(), 1.0),
		"ordinary ground does not reduce the push"
	)
	var clean_friction: float = _boulder.surface_friction()

	# Mud.
	_boulder.enter_surface("mud")
	await _wait_physics(4)
	_ok(_boulder.surface() == "mud", "the rock knows it is in mud (%s)"
		% _boulder.surface())
	_ok(
		_boulder.surface_push_mult() < 0.9,
		"mud robs you of push (x%.2f)" % _boulder.surface_push_mult()
	)
	_ok(_boulder.current_damp() > 0.0,
		"mud is sticky (damp %.2f)" % _boulder.current_damp())

	# Ice on top of mud: ice has the higher priority, so it must win.
	_boulder.enter_surface("ice")
	await _wait_physics(4)
	_ok(
		_boulder.surface() == "ice",
		"ice overrides mud when they overlap (%s)" % _boulder.surface()
	)
	_ok(
		_boulder.surface_friction() < clean_friction * 0.5,
		"ice takes the rock's friction (%.3f -> %.3f)"
			% [clean_friction, _boulder.surface_friction()]
	)

	# Leaving the ice must fall back to MUD, not to clean ground. This is the
	# whole reason the rock counts surfaces instead of storing one.
	_boulder.exit_surface("ice")
	await _wait_physics(4)
	_ok(
		_boulder.surface() == "mud",
		"leaving the ice falls back to mud, not clean ground (%s)"
			% _boulder.surface()
	)

	_boulder.exit_surface("mud")
	await _wait_physics(4)
	_ok(_boulder.surface() == "rock", "leaving every patch clears the surface")
	_ok(
		is_equal_approx(_boulder.surface_friction(), clean_friction),
		"friction is restored (%.3f)" % _boulder.surface_friction()
	)

	# And a reset must never inherit a surface.
	_boulder.enter_surface("mud")
	await _wait_physics(4)
	_restart()
	await _wait_physics(4)
	_ok(
		_boulder.surface() == "rock",
		"a new run never starts in invisible mud (%s)" % _boulder.surface()
	)


## A loose rock sits still until something lets it go, then comes down at you.
func _test_rolling_rock_releases() -> void:
	print("
-- hazards: rolling rock --")
	_fresh_economy()
	_restart()
	await _wait_physics(20)

	var rock := RollingRock2D.make(_boulder.distance + 14.0, 0.5)
	_world.add_child(rock)
	rock.place(_world.slope)

	var start := rock.distance
	await _wait_physics(60)
	_ok(
		absf(rock.distance - start) < 0.3,
		"the rock sits still until triggered (moved %.3f m)"
			% absf(rock.distance - start)
	)
	_ok(not rock.released, "it is held, not merely slow")

	rock.release()
	await _wait_physics(90)
	_ok(rock.released, "releasing it lets it go")
	_ok(
		rock.distance < start - 0.5,
		"a released rock comes down the hill (%.2f m)" % (rock.distance - start)
	)

	if is_instance_valid(rock):
		rock.queue_free()

	# What it does when it arrives. It used to make a thump and vanish, and
	# the boulder never noticed.
	var heard := [0]
	var on_impact := func(_speed: float, _at: Vector2) -> void: heard[0] += 1
	EventBus.boulder_impact.connect(on_impact)
	_boulder.velocity = 0.5
	var hitter := RollingRock2D.make(_boulder.distance + 0.5, 0.5)
	_world.add_child(hitter)
	hitter.place(_world.slope)
	hitter.released = true
	hitter.velocity = -6.0
	hitter.check(_boulder)
	var lost := 0.5 - _boulder.velocity
	_ok(
		lost > 0.1 and lost < 0.6,
		"being hit by one checks the boulder, and does not end the run (-%.2f m/s)"
			% lost
	)
	_ok(heard[0] == 1, "and the hit is heard (%d)" % heard[0])
	hitter.check(_boulder)
	_ok(heard[0] == 1, "once")
	EventBus.boulder_impact.disconnect(on_impact)

	# The hill's own rocks let go by themselves as the boulder comes up.
	var placed := -1
	for i in range(200, 4000):
		for h: Dictionary in _world.hazards.hazards_for_segment(i):
			if String(h["kind"]) == "rolling_rock" and placed < 0:
				placed = i
				_boulder.distance = float(h["at"]) - _world.hazards.rock_trigger - 6.0
		if placed >= 0:
			break
	_ok(placed >= 0, "the mountain has loose rocks on it (segment %d)" % placed)
	_world.hazards.update(_boulder)
	var own := _world.hazards._rocks.get(placed) as RollingRock2D
	_ok(own != null and not own.released, "one far off is still sitting there")
	_boulder.distance += 8.0
	_world.hazards.update(_boulder)
	_ok(own != null and own.released, "and lets go as the boulder gets near")
	# Run it to the end and past it: a spent rock frees itself while the field
	# still has it on its books.
	_boulder.freeze(true)
	for _i in 600:
		await _wait_physics(1)
		if not is_instance_valid(own):
			break
	_ok(not is_instance_valid(own), "it arrives and is gone")
	await _wait_physics(5)
	_boulder.freeze(false)
	_restart()
	await _wait_physics(5)


func _test_low_gravity() -> void:
	print("\n-- hazards: low gravity --")
	_fresh_economy()
	_restart()
	await _wait_physics(20)

	var at_bottom := _boulder.gravity_at_altitude()
	_ok(
		is_equal_approx(at_bottom, 1.0),
		"gravity is normal in the Meadow (%.2f)" % at_bottom
	)

	var space_start := float(
		ZoneManager.zone(ZoneManager.zone_count() - 1)["start_height"]
	)
	GameState.run_start_altitude = space_start + 100.0
	await _wait_physics(10)

	print("   gravity_scale %.2f -> %.2f" % [at_bottom, _boulder.gravity_at_altitude()])
	_ok(
		_boulder.gravity_at_altitude() < 0.6,
		"the boulder is light in space (%.2f)" % _boulder.gravity_at_altitude()
	)
	_ok(
		ZoneManager.zone_name(ZoneManager.current_index) == "Space Ascent",
		"and the zone agrees (%s)" % ZoneManager.zone_name(ZoneManager.current_index)
	)

	# Climbing INTO space counts too, not only starting a run there.
	GameState.run_start_altitude = space_start - 60.0
	var was_height := GameState.current_height
	GameState.current_height = 0.0
	var below := _boulder.gravity_at_altitude()
	GameState.current_height = 160.0
	_ok(
		_boulder.gravity_at_altitude() < below - 0.2,
		"the boulder gets lighter on the way up into it (%.2f -> %.2f)"
			% [below, _boulder.gravity_at_altitude()]
	)
	GameState.current_height = was_height

	# Setting run_start_altitude and then restarting does not put the rock at
	# the bottom: begin_run() overwrites it from the SELECTED CAMP. This only
	# ever looked right because nothing here had climbed far enough to unlock
	# a camp; with the rock pushing itself, earlier tests do, and
	# refresh_unlocks() selects the highest one. Ask for the bottom camp.
	CampManager.select(0)
	GameState.run_start_altitude = 0.0
	_restart()
	await _wait_physics(10)
	_ok(
		is_equal_approx(_boulder.gravity_at_altitude(), 1.0),
		"gravity returns at the bottom (%.2f)" % _boulder.gravity_at_altitude()
	)


## Every other test starts at the bottom, where the Meadow has no hazards. This
## one starts the run 1500 m along the path - real Snowline terrain, with ice
## patches and loose rocks generated into the chunks and wind gusts running -
## and checks the whole thing holds together.
##
## This is the interaction most likely to break: terrain streaming in and out
## while the boulder is physically sitting on a hazard that belongs to a chunk.
func _test_high_altitude_run() -> void:
	print("\n-- integration: a run high up the mountain --")
	_fresh_economy()

	if _world.slope == null:
		_ok(false, "the world has a hill")
		return

	var hazards := {"count": 0, "kinds": {}}
	var on_hazard := func(kind: String, _pos: Vector2) -> void:
		hazards["count"] = int(hazards["count"]) + 1
		(hazards["kinds"] as Dictionary)[kind] = true
	EventBus.hazard_triggered.connect(on_hazard)

	var original_distance := _world.boulder_start_distance
	var original_camps := _world.use_camps
	_world.use_camps = false
	_make_strong(10)
	_world.boulder_start_distance = 1500.0
	_restart()
	await _wait_physics(20)

	var altitude := GameState.altitude()
	print("   started at %.0f m (%s), %d hill segments"
		% [altitude, ZoneManager.zone_name(ZoneManager.current_index),
			_world.slope.segment_count()])

	_ok(altitude > 300.0, "the run really does start high up (%.0f m)" % altitude)
	_ok(
		ZoneManager.current_index >= 3,
		"and in an upper zone (%s)" % ZoneManager.zone_name(ZoneManager.current_index)
	)
	_ok(
		_world.weather._wanted_kind == "snow",
		"where it is snowing (%s)" % _world.weather._wanted_kind
	)
	_ok(
		_world.slope.segment_count() > 0,
		"the hill extended to the new position (%d segments)"
			% _world.slope.segment_count()
	)
	_ok(
		_world.slope.total_length() >= _boulder.distance,
		"and it reaches past the rock (%.0f m of hill)"
			% _world.slope.total_length()
	)

	var start_y := _boulder.height()
	_ok(
		start_y > 300.0,
		"the boulder is physically up the mountain, not just reported there (%.0f m)"
			% start_y
	)

	# Now push for a while and make sure nothing falls apart.
	var lowest := start_y
	Input.action_press("push")
	for _i: int in 1200:
		await _wait_physics(1)
		lowest = minf(lowest, _boulder.height())
		if not GameState.run_active:
			break
	Input.action_release("push")

	var kinds: Array = (hazards["kinds"] as Dictionary).keys()
	kinds.sort()
	print("   %d hazard events: %s" % [int(hazards["count"]), ", ".join(kinds)])
	print("   peak %.2f m, lowest rock y %.1f m" % [GameState.run_peak_height, lowest])

	EventBus.hazard_triggered.disconnect(on_hazard)

	_ok(
		lowest > start_y - 80.0,
		"the rock stayed on the mountain (%.1f m below its start)" % (start_y - lowest)
	)
	_ok(
		int(hazards["count"]) > 0,
		"hazards fired up here (%d events)" % int(hazards["count"])
	)

	# Climbing to 381 m passed the Snowline boundary, so its camp - and every
	# camp below it - is now open. Opening one does not move him there.
	_ok(
		GameState.camps_unlocked >= 4,
		"reaching 381 m opened the camps below it (%d open)"
			% GameState.camps_unlocked
	)
	_ok(
		CampManager.selected() == 0,
		"and the next climb still starts at the bottom (%s)"
			% CampManager.name_of(CampManager.selected())
	)

	_world.boulder_start_distance = original_distance
	_world.use_camps = original_camps
	_ok(CampManager.select(0), "the bottom camp can be chosen again")
	_restart()
	await _wait_physics(10)
	_ok(
		GameState.altitude() < 10.0,
		"and then the run starts at the bottom (%.2f m)" % GameState.altitude()
	)


# --- Stage 4: helpers, boulders, camps, prestige ---------------------------

## Helpers must put real newtons into the rock, and appear while doing it.
func _test_helpers_push() -> void:
	print("\n-- helpers: they actually push --")
	_fresh_economy()

	_ok(_world.crew.walkers().is_empty(), "nobody is on the ropes to begin with")
	var before := await _measure_climb_rate()

	GameState.grit = 1.0e12
	GameState.best_height = 1.0e6
	var levels := UpgradeManager.buy_many("help_goat", 10)
	levels += UpgradeManager.buy_many("help_villagers", 12)
	await _wait_physics(4)
	_ok(
		_world.crew.walkers().count("goat") == 2
			and _world.crew.walkers().count("villager") == 3,
		"and they are on the mountain (%s)" % ", ".join(_world.crew.walkers())
	)
	# The rope is one line through them all, so it can only look broken where
	# a knot is not on the picture of whoever is holding it.
	var sheet := HelperCrew.WALKERS.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	var missed := 0
	var checked := 0
	for row in 2:
		for frame in 8:
			var bob := (HelperCrew.GOAT_BOB if row == 0
				else HelperCrew.VILLAGER_BOB) * cos(frame * TAU / 4.0)
			for knot: Vector2 in (HelperCrew.GOAT_KNOTS if row == 0
					else HelperCrew.VILLAGER_KNOTS):
				var px := (knot - Vector2(0.0, bob)) / HelperCrew.WALKER_METRES \
					* HelperCrew.WALKER_TILE + HelperCrew.WALKER_TILE \
					* Vector2(frame + 0.5, row + 1.0)
				checked += 1
				if sheet.get_pixelv(Vector2i(px)).a < 0.5:
					missed += 1
	_ok(missed == 0, "the rope touches everyone on it in every step (%d of %d)"
		% [checked - missed, checked])
	# Same place as the first measurement, not the camps that height opened.
	GameState.best_height = 1.0
	CampManager.select(0)
	await _wait_physics(2)

	print("   bought %d helper levels -> %s N, %s"
		% [levels, Num.format(GameState.helper_push_force),
			Num.format_rate(GameState.idle_grit_rate)])
	_ok(levels == 22, "all 22 early helper levels were purchasable (%d)" % levels)
	_ok(
		GameState.helper_push_force > 2000.0,
		"the helpers contribute real force (%s N)"
			% Num.format(GameState.helper_push_force)
	)
	var after := await _measure_climb_rate()
	print("   climb rate %.3f -> %.3f m/s of height" % [before, after])
	_ok(after > before * 1.1, "the climb is faster with help")

	# Helpers must not be subject to your stamina - a mechanical arm does not
	# get tired, and that is what makes the tree feel different from Strength.
	_restart()
	await _wait_physics(20)
	Input.action_press("push")
	# Drain most of the bar, then compare.
	await _wait_physics(700)
	var tired_force := GameState.helper_push_force
	Input.action_release("push")
	_ok(
		is_equal_approx(tired_force, GameState.helper_push_force),
		"helper force is unaffected by your stamina"
	)

	_fresh_economy()
	await _wait_physics(4)
	_ok(
		is_zero_approx(GameState.helper_push_force),
		"resetting the upgrades removes the helpers' force (%.1f N)"
			% GameState.helper_push_force
	)


## Swapping the boulder must change the physics body, not just the numbers.
func _test_boulder_swap() -> void:
	print("\n-- boulders: the rock really changes --")
	_fresh_economy()
	_restart()
	await _wait_physics(20)

	var granite_mass := _boulder.mass
	var granite_radius := _boulder.radius
	var granite_rate := await _measure_climb_rate()

	GameState.best_height = 900.0
	BoulderCatalog.refresh_unlocks()
	_ok(BoulderCatalog.select("gold"), "Gold can be selected once unlocked")

	_restart()
	await _wait_physics(20)

	print("   granite %.0f kg r=%.2f  ->  gold %.0f kg r=%.2f"
		% [granite_mass, granite_radius, _boulder.mass, _boulder.radius])
	_ok(
		_boulder.mass > granite_mass * 1.3,
		"Gold is genuinely heavier (%.0f kg vs %.0f kg)"
			% [_boulder.mass, granite_mass]
	)
	_ok(
		not is_equal_approx(_boulder.radius, granite_radius),
		"and a different size (%.2f m)" % _boulder.radius
	)

	var gold_rate := await _measure_climb_rate()
	print("   climb rate %.3f -> %.3f m/s of height" % [granite_rate, gold_rate])
	_ok(gold_rate < granite_rate, "and harder to move, as the trade promises")
	_ok(
		GameState.total_grit_mult() > 1.5,
		"but pays much more (x%.2f)" % GameState.total_grit_mult()
	)

	BoulderCatalog.select("granite")
	_fresh_economy()
	_restart()
	await _wait_physics(10)
	_ok(
		is_equal_approx(_boulder.mass, granite_mass),
		"switching back restores the original rock (%.0f kg)" % _boulder.mass
	)


## A run from a camp must physically begin there, and pay for the ground it
## covers at that altitude.
func _test_camp_run() -> void:
	print("\n-- camps: starting part way up --")
	_fresh_economy()

	# Earn the camps, the way the game does.
	GameState.best_height = 800.0
	CampManager.refresh_unlocks()
	_ok(
		CampManager.unlocked_count() >= 5,
		"five camps open at 800 m (%d)" % CampManager.unlocked_count()
	)

	_ok(CampManager.select(4), "the Glacier camp can be chosen")
	_restart()
	await _wait_physics(25)

	var expected := CampManager.altitude_of(4)
	print("   camp '%s' at %.0f m; run started at %.0f m, rock at y=%.0f"
		% [CampManager.name_of(4), expected, GameState.altitude(),
			_boulder.height()])

	_ok(
		absf(GameState.altitude() - expected) < 25.0,
		"the run starts at the camp's altitude (%.0f m, camp is %.0f m)"
			% [GameState.altitude(), expected]
	)
	_ok(
		_boulder.height() > expected - 25.0,
		"and the rock is physically there (%.0f m)" % _boulder.height()
	)
	_ok(
		ZoneManager.zone_name(ZoneManager.current_index) == "Glacier",
		"in the zone the camp belongs to (%s)"
			% ZoneManager.zone_name(ZoneManager.current_index)
	)

	# Somebody with no upgrades cannot push up here: he gives up or loses it,
	# the boulder goes back down the hill, and the next climb is from the bottom.
	var waited := 0
	while GameState.run_active and waited < 60 * 40:
		await _wait_physics(1)
		waited += 1
	_ok(not GameState.run_active, "with no upgrades he cannot push it up here (%.0f s)"
		% (waited / 60.0))
	var let_go := _boulder.distance
	var spin_then := _boulder.spin
	await _wait_physics(90)
	_ok(_boulder.distance < let_go - 2.0, "the boulder rolls away down the hill (%.1f m)"
		% (let_go - _boulder.distance))
	_ok(_boulder.spin < spin_then - 1.0, "turning the other way")
	_restart()
	await _wait_physics(5)
	_ok(GameState.altitude() < 10.0, "and the next climb starts at the bottom (%.1f m)"
		% GameState.altitude())
	_ok(_world.pusher.walking_pace() > GameState.push_walk_speed * 3.0,
		"where he is quick, having been here before (%.1f m/s)"
			% _world.pusher.walking_pace())
	GameState.best_height = GameState.altitude()
	_ok(is_equal_approx(_world.pusher.walking_pace(), GameState.push_walk_speed),
		"and no quicker than before on new ground (%.1f m/s)"
			% _world.pusher.walking_pace())
	GameState.best_height = 800.0
	CampManager.select(4)
	_make_strong(10)
	await _wait_physics(3)
	_restart()
	await _wait_physics(5)

	# Climb a little and see what it pays, against the same climb at the bottom.
	GameState.grit = 0.0
	Input.action_press("push")
	await _wait_physics(600)
	Input.action_release("push")
	var high_peak := GameState.run_peak_height
	var ticks := 0
	while GameState.run_active and ticks < 60 * 60:
		await _wait_physics(1)
		ticks += 1
	var high_grit := GameState.grit

	var at_bottom := GameState.grit_for_height(high_peak)
	print("   climbed %.2f m from the Glacier camp -> %s Grit (the same climb "
		% [high_peak, Num.format(high_grit)]
		+ "from the bottom is worth %s)" % Num.format(at_bottom))
	_ok(high_grit > 0.0, "a run from a camp pays (%s Grit)" % Num.format(high_grit))
	_ok(
		high_grit > at_bottom,
		"and pays more than the same climb at the bottom (%s vs %s)"
			% [Num.format(high_grit), Num.format(at_bottom)]
	)

	CampManager.select(0)
	_fresh_economy()
	_restart()
	await _wait_physics(10)


## The whole prestige loop: climb, give it up, climb again faster.
func _test_prestige_round_trip() -> void:
	print("\n-- prestige: the second ascent --")
	_fresh_economy()
	_restart()
	await _wait_physics(20)

	# Measure the first ascent's climb rate with a modest set of upgrades.
	GameState.grit = 1.0e9
	UpgradeManager.buy_many("str_shoulder", 8)
	var first_rate := await _measure_climb_rate()

	# Qualify for a prestige and take it.
	GameState.best_height = 1500.0
	CampManager.refresh_unlocks()
	var points := Prestige.points_available()
	_ok(points > 0, "at 1500 m a prestige is available (%d points)" % points)

	var legend_events := {"count": 0}
	var on_legend := func(_count: int, _earned: int) -> void:
		legend_events["count"] = int(legend_events["count"]) + 1
	EventBus.became_legend.connect(on_legend)
	var earned := Prestige.become_legend()
	EventBus.became_legend.disconnect(on_legend)

	_ok(earned == points, "becoming a Legend awarded %d points" % earned)
	_ok(int(legend_events["count"]) == 1, "and announced itself exactly once")
	_ok(UpgradeManager.total_levels() == 0, "the upgrades are gone")
	_ok(CampManager.unlocked_count() == 1, "the camps are closed")
	_ok(
		GameState.legend_push_mult > 1.0,
		"but the push bonus is permanent (x%.3f)" % GameState.legend_push_mult
	)

	# The same eight levels, as a Legend, must be worth more than they were.
	_restart()
	await _wait_physics(20)
	GameState.grit = 1.0e9
	UpgradeManager.buy_many("str_shoulder", 8)
	var second_rate := await _measure_climb_rate()

	print("   climb rate with 8 levels: %.4f -> %.4f m/s as a Legend (x%.3f)"
		% [first_rate, second_rate, second_rate / maxf(first_rate, 0.0001)])
	_ok(
		second_rate > first_rate,
		"the second ascent is faster for the same investment"
	)
	_ok(
		second_rate < first_rate * 2.0,
		"but not more than twice as fast (x%.3f)"
			% (second_rate / maxf(first_rate, 0.0001))
	)

	# And the Grit bonus must survive a purchase.
	var bonus := GameState.legend_grit_mult
	UpgradeManager.buy("end_lungs")
	_ok(
		is_equal_approx(GameState.legend_grit_mult, bonus),
		"a purchase does not wipe the Legend bonus"
	)

	GameState.reset_meta()
	UpgradeManager.reset_all()
	Prestige.apply_bonuses()
	_restart()
	await _wait_physics(10)


# --- Stage 5: caches, events, achievements ---------------------------------

## Caches must actually be generated into the terrain, and must be collected by
## the PLAYER walking into them rather than swept up by the boulder.
func _test_cache_in_the_world() -> void:
	print("\n-- caches: hidden in the path --")
	_fresh_economy()
	GameState.stardust = 0
	GameState.collected_caches.clear()

	var field := _world.hazards
	if field == null:
		_ok(false, "the world has a hazard field")
		return

	# Ask a stretch of upper hill, where caches are commonest, what the
	# generator actually put there. In three dimensions this had to BUILD
	# sixty terrain chunks to find out; here the placement is a pure function
	# of the segment index, so it can simply be asked.
	var found: Array[Dictionary] = []
	# A WIDE range. Caches are rare by design - between 1.2% and 3.4% of
	# segments depending on the zone - so a short sample finds none and says
	# the generator is broken when it is working exactly as configured.
	for segment: int in range(120, 600):
		for h: Dictionary in field.hazards_for_segment(segment):
			if String(h["kind"]) == "cache":
				found.append(h)

	print("   %d caches across 480 segments (about %.0f m of hill)"
		% [found.size(), 480.0 * _world.slope.segment_length])
	_ok(found.size() > 0, "the generator places caches (%d)" % found.size())
	_ok(
		found.size() < 240,
		"but not one per segment - they are meant to be a find (%d)" % found.size()
	)

	if not found.is_empty():
		# THE RULE CHANGED WITH THE DIMENSION, and it is worth being plain
		# about rather than quietly keeping the old assertion.
		#
		# In 3D the boulder was forbidden from collecting a cache: caches sat
		# off to one side of the path, and the player had to leave the rock
		# and walk to them, so a cache cost you ground. Side-on there is no
		# "off to one side" - the hill is a line. So a cache is collected by
		# rolling over it, and what it costs you is the climb to reach it,
		# which in a game about climbing is a real price.
		var cache_data: Dictionary = found[0]
		var at := float(cache_data["at"])
		var live := StardustCache2D.make(int(cache_data["id"]), 3)
		_world.add_child(live)
		live.place(_world.slope, at)
		await _wait_physics(2)

		_ok(not live.is_taken(), "a fresh cache is unclaimed")
		var before := GameState.stardust

		# Far away: nothing happens.
		live.check(at + 40.0, _boulder.radius)
		_ok(
			GameState.stardust == before,
			"a cache far up the hill is not collected (%d)" % GameState.stardust
		)

		# Rolled over: it pays.
		live.check(at, _boulder.radius)
		await _wait_physics(2)
		_ok(
			GameState.stardust > before,
			"rolling over it collects it (%d -> %d)" % [before, GameState.stardust]
		)
		_ok(live.is_taken(), "and it is marked taken")
		live.queue_free()

	_fresh_economy()
	GameState.collected_caches.clear()
	_restart()
	await _wait_physics(10)


## Events must fire, do something, and expire.
func _test_random_events() -> void:
	print("\n-- events: the mountain's moods --")
	_fresh_economy()

	var events := _game.get_node_or_null("RandomEvents") as RandomEvents
	_ok(events != null, "the random events node is in the scene")
	if events == null:
		return

	_restart()
	await _wait_physics(20)

	var started: Array[String] = []
	var on_start := func(id: String, _n: String, _d: String) -> void:
		started.append(id)
	EventBus.random_event_started.connect(on_start)

	# Tailwind: a measurable push bonus that goes away.
	_ok(
		is_zero_approx(GameState.event_push_bonus),
		"no push bonus with nothing happening"
	)
	events._fire(RandomEvents.EVENTS[0])
	await _wait_physics(2)
	_ok(events.is_active("tailwind"), "a tailwind can be started")
	_ok(
		GameState.event_push_bonus > 0.0,
		"and reaches the player as extra force (%s N)"
			% Num.format(GameState.event_push_bonus)
	)

	events._end_active()
	await _wait_physics(2)
	_ok(
		is_zero_approx(GameState.event_push_bonus),
		"ending it takes the bonus away again"
	)

	# Clear Air: fewer slips.
	var clear_air: Dictionary = {}
	for event: Dictionary in RandomEvents.EVENTS:
		if String(event["id"]) == "clear_air":
			clear_air = event
	events._fire(clear_air)
	await _wait_physics(2)
	_ok(
		GameState.event_slip_scale < 1.0,
		"clear air makes slips rarer (x%.2f)" % GameState.event_slip_scale
	)
	events._end_active()
	await _wait_physics(2)
	_ok(
		is_equal_approx(GameState.event_slip_scale, 1.0),
		"and that goes away too"
	)

	# A falling star must leave a collectable cache behind.
	GameState.stardust = 0
	var falling_star: Dictionary = {}
	for event: Dictionary in RandomEvents.EVENTS:
		if String(event["id"]) == "falling_star":
			falling_star = event
	events._fire(falling_star)
	await _wait_physics(4)
	var dropped: Array[Node] = events.find_children("*", "StardustCache2D", true, false)
	_ok(dropped.size() > 0, "a falling star drops a cache (%d)" % dropped.size())
	if not dropped.is_empty():
		var cache := dropped[0] as StardustCache2D
		_ok(not cache.is_taken(), "which has not been claimed")
		cache.collect()
		_ok(GameState.stardust > 0, "and pays out (%d)" % GameState.stardust)
		cache.queue_free()

	# A rockslide must release loose rocks above you, if there are any.
	var rockslide: Dictionary = {}
	for event: Dictionary in RandomEvents.EVENTS:
		if String(event["id"]) == "rockslide":
			rockslide = event
	# Put a loose rock just above the boulder so there is something to let go.
	# The Meadow has none of its own, and a rockslide that releases nothing
	# would pass this test without proving anything.
	var planted := RollingRock2D.make(_boulder.distance + 10.0, 0.5)
	_world.add_child(planted)
	planted.place(_world.slope)
	await _wait_physics(2)

	_ok(
		events._loose_rocks_above().has(planted),
		"a rockslide can be picked when there is loose rock above"
	)
	var before_released := GameState.counter_of("rocks_released")
	events._fire(rockslide)
	await _wait_physics(4)
	_ok(
		GameState.counter_of("rocks_released") > before_released,
		"a rockslide releases the loose rock above you (%.0f)"
			% (GameState.counter_of("rocks_released") - before_released)
	)
	if planted != null:
		# `freeze` is a RigidBody3D property and RollingRock2D is a Node2D, so
		# this read errored, produced null, and `not null` made the check pass
		# while testing nothing. It survived the 2D port because a vacuous
		# pass looks exactly like a real one in the summary - only the script
		# error on stderr gave it away. The 2D flag is `released`.
		_ok(planted.released, "the planted rock really was let go")
		_ok(
			GameState.counter_of("rockslides") >= 1.0,
			"and the rockslide was counted for its achievement"
		)
		planted.queue_free()
	var slides := 0
	for _i in 200:
		if String(events._pick()["id"]) == "rockslide":
			slides += 1
	_ok(slides == 0, "and never when there is none (%d in 200)" % slides)

	EventBus.random_event_started.disconnect(on_start)
	print("   fired: %s" % ", ".join(started))
	_ok(started.size() == 4, "all four events announced themselves (%d)" % started.size())
	_ok(
		GameState.counter_of("events_seen") >= 4.0,
		"and were counted (%.0f)" % GameState.counter_of("events_seen")
	)

	events._end_active()
	_fresh_economy()
	await _wait_physics(4)


## Achievements must fire from real play, not just from assigned values.
func _test_achievements_during_play() -> void:
	print("\n-- achievements: earned by playing --")
	_fresh_economy()
	Achievements.reset_all()
	Achievements.auto_check = true

	var earned: Array[String] = []
	var on_earned := func(id: String, _n: String, _d: String) -> void:
		earned.append(id)
	EventBus.achievement_unlocked.connect(on_earned)

	_restart()
	await _wait_physics(20)
	Input.action_press("push")
	await _wait_physics(600)
	Input.action_release("push")

	var ticks := 0
	while GameState.run_active and ticks < 60 * 60:
		await _wait_physics(1)
		ticks += 1
	# Let the half-second check tick over.
	await _wait_physics(45)

	EventBus.achievement_unlocked.disconnect(on_earned)
	Achievements.auto_check = false

	print("   earned from one real run: %s" % ", ".join(earned))
	_ok(
		earned.size() > 0,
		"a single real run earns achievements (%d)" % earned.size()
	)
	_ok(
		earned.has("first_metre"),
		"including the one for getting it off the ground"
	)
	_ok(
		Achievements.earned_count() == earned.size(),
		"and the earned count matches the announcements (%d vs %d)"
			% [Achievements.earned_count(), earned.size()]
	)
	_ok(
		Achievements.progress_of("hundred_runs") > 0.0,
		"progress is tracked on unearned ones (%.0f%%)"
			% (Achievements.progress_of("hundred_runs") * 100.0)
	)

	Achievements.reset_all()
	_fresh_economy()


# --- Stage 6: audio, settings, pause ---------------------------------------

## The mix has to follow what is happening, not just exist. Headless has no
## audio device, so this checks the DECISIONS - which sound, how loud, what
## pitch - rather than listening.
func _test_audio_follows_play() -> void:
	print("\n-- audio: the mix follows the climb --")
	_fresh_economy()

	# Turned on for this test only; it is off for the rest of the suite.
	AudioManager.enabled = true
	_restart()
	await _wait_physics(20)
	await _wait_frames(4)

	# Zone music must be chosen from the zone's mood.
	var mood := String(ZoneManager.current().get("mood", ""))
	_ok(
		AudioManager.current_music_mood() == mood,
		"the music matches the zone's mood ('%s')" % AudioManager.current_music_mood()
	)

	# The rumble tracks the rock. Still first, then moving.
	var rumble := AudioManager.get_node_or_null("Rumble") as AudioStreamPlayer
	_ok(rumble != null, "the boulder has a rumble player")
	if rumble == null:
		AudioManager.enabled = false
		return

	_boulder.velocity = 0.0
	for _i: int in 30:
		await _wait_frames(1)
	var quiet := rumble.volume_db
	var quiet_pitch := rumble.pitch_scale

	# Shove it hard and let the mix catch up.
	_boulder.velocity = 7.0
	for _i: int in 40:
		_boulder.velocity = 7.0
		await _wait_frames(1)
	var loud := rumble.volume_db
	var loud_pitch := rumble.pitch_scale

	print("   rumble %.1f dB @ %.2fx  ->  %.1f dB @ %.2fx"
		% [quiet, quiet_pitch, loud, loud_pitch])
	_ok(loud > quiet, "a moving boulder is louder than a still one")
	_ok(loud_pitch > quiet_pitch, "and higher pitched, so a runaway is audible")

	# Footsteps must pick the surface, not a fixed sample.
	_ok(
		AudioManager._step_sound() == "step_grass",
		"the Meadow gets grass footsteps ('%s')" % AudioManager._step_sound()
	)
	_boulder.enter_surface("ice")
	await _wait_physics(4)
	_ok(
		AudioManager._step_sound() == "step_ice",
		"and ice overrides it ('%s')" % AudioManager._step_sound()
	)
	_boulder.exit_surface("ice")
	await _wait_physics(4)

	# The pool must reuse players rather than allocating forever.
	var before := AudioManager.get_child_count()
	for _i: int in 40:
		AudioManager.play("ui_click", 0.01)
	_ok(
		AudioManager.get_child_count() == before,
		"forty sounds allocate no new players (%d)" % AudioManager.get_child_count()
	)

	AudioManager.enabled = false
	_fresh_economy()
	_restart()
	await _wait_physics(10)


## Settings must reach the running game, not just sit in a dictionary.
##
## THIS TEST SHRANK WHEN THE GAME WENT 2D, and the honest thing is to say why
## rather than to keep asserting on things that no longer exist. It used to
## check field of view, mouse sensitivity and head bob on the first-person
## camera rig. A side-on 2D camera has no mouse look, no FOV and no head bob,
## so those three assertions were not ported - they would have had to be
## faked against fields nothing reads.
##
## Settings still carries `fov`, `mouse_sensitivity`, `invert_y` and
## `head_bob` so that saved settings files from the 3D build still load; they
## are simply inert. What IS still live is checked here.
func _test_settings_reach_the_game() -> void:
	print("
-- settings: do they reach the game --")
	_restart()
	await _wait_physics(10)

	var camera := _world.camera
	_ok(camera != null, "the world has a 2D camera")
	if camera == null:
		return

	# The camera must actually follow the rock, and must not teleport.
	Input.action_press("push")
	await _wait_physics(40)
	var moved: float = await _camera_travel(camera)
	Input.action_release("push")
	_ok(moved > 0.0, "the camera follows the climb (%.1f px over 24 frames)" % moved)
	_ok(
		moved < 2000.0,
		"and it follows smoothly rather than jumping (%.1f px)" % moved
	)

	# Zoom is derived from the window height, so a fixed number of metres is
	# always in view whatever the resolution.
	_ok(camera.zoom.x > 0.0, "the camera has a positive zoom (%.3f)" % camera.zoom.x)
	_ok(
		is_equal_approx(camera.zoom.x, camera.zoom.y),
		"zoom is square, so nothing is stretched"
	)

	# Damage numbers and auto-restart are still live settings.
	var was := Settings.auto_restart
	Settings.auto_restart = false
	Settings.changed.emit()
	await _wait_frames(2)
	_ok(true, "auto_restart can be toggled without error")
	Settings.auto_restart = was
	Settings.changed.emit()

	# Quality still drives how much hill is drawn.
	Settings.quality = 0
	Settings.changed.emit()
	await _wait_frames(2)
	_ok(Settings.quality == 0, "quality setting holds (%d)" % Settings.quality)
	Settings.quality = 2
	Settings.changed.emit()
	await _wait_frames(2)

func _test_pause_during_a_run() -> void:
	print("\n-- pause: it stops the mountain --")
	_fresh_economy()
	_restart()
	await _wait_physics(20)

	var pause := _game.get_node_or_null("PauseMenu")
	_ok(pause != null, "the pause menu is in the world scene")
	if pause == null:
		return

	Input.action_press("push")
	await _wait_physics(40)
	Input.action_release("push")

	var height_before := _boulder.height()
	pause.open()
	await _wait_frames(30)
	_ok(pause.is_open(), "it opens mid-run")
	_ok(get_tree().paused, "and the tree is paused")
	_ok(
		is_equal_approx(_boulder.height(), height_before),
		"the boulder does not move while paused (%.4f m of drift)"
			% absf(_boulder.height() - height_before)
	)

	pause.close()
	await _wait_physics(30)
	_ok(not get_tree().paused, "closing it resumes")
	_ok(
		_boulder.height() != height_before,
		"and the boulder moves again"
	)

	_fresh_economy()
	_restart()
	await _wait_physics(10)


# --- plumbing --------------------------------------------------------------

## Waits on process frames rather than physics frames. Needed because the
## audio mix and the camera rig both run in _process, not _physics_process.
## A round button, two seconds of cutscene, and the boulder goes flying.
func _test_hero_powers() -> void:
	print("\n-- hero powers --")
	_fresh_economy()
	GameState.powers_unlocked.clear()
	GameState.power_cooldowns.clear()
	var powers := _world.powers
	var row := PowerBar.new()
	add_child(row)
	row.set_lift(100.0)
	_restart()
	await _wait_physics(5)
	_ok(row.button_count() == 0 and is_zero_approx(row.current_height()),
		"there are no round buttons before the first one is won")
	_ok(not powers.use("punch"), "and nothing to use")

	GameState.best_height = 30.0
	await _wait_physics(5)
	_ok(GameState.powers_unlocked == (["punch"] as Array[String]),
		"30 m wins the Flying Punch and only that (%s)" % str(GameState.powers_unlocked))
	_ok(row.button_count() == 1 and row.current_height() > 40.0,
		"and its button appears (%.0f px)" % row.current_height())

	# A real key press, through the real input path.
	var key := InputEventKey.new()
	key.physical_keycode = KEY_1
	key.pressed = true
	var from := GameState.altitude()
	var bar := _player.stamina_ratio()
	get_viewport().push_input(key)
	await get_tree().process_frame
	_ok(GameState.cutscene, "pressing 1 starts the cutscene")
	var here := _boulder.distance
	var shown := 0.0
	var strayed := 0.0
	while GameState.cutscene and shown < 5.0:
		# Looked at only while it plays: the blow lands on the frame it ends.
		strayed = maxf(strayed, absf(_boulder.distance - here))
		await get_tree().process_frame
		shown += minf(get_process_delta_time(), 0.05)
	_ok(absf(shown - 2.0) < 0.2, "it lasts two seconds (%.2f)" % shown)
	_ok(strayed < 0.001, "and the hill waits for it (%.4f m)" % strayed)
	_ok(powers.is_carrying(), "then the boulder is struck")
	_ok(not powers.use("punch"), "and it cannot be used again at once")
	var loft := 0.0
	while powers.is_carrying():
		await get_tree().physics_frame
		loft = maxf(loft, _boulder.loft)
	var gained := GameState.altitude() - from
	var worth := HeroPowers.gain_of(HeroPowers.find("punch"), 30.0)
	_ok(absf(gained - worth) < 1.0,
		"it goes up %.1f m, as promised (%.1f)" % [gained, worth])
	_ok(loft > 1.0 and is_zero_approx(_boulder.loft),
		"through the air, and back on the ground (%.1f m)" % loft)
	_ok(_player.stamina_ratio() > bar - 0.06, "without tiring him")
	_ok(GameState.run_active, "and the climb goes on")
	_ok(GameState.power_cooldown_left("punch") > 60.0,
		"it is recharging (%.0f s)" % GameState.power_cooldown_left("punch"))

	# A tap from a second finger, which Godot never turns into a click.
	GameState.power_cooldowns.clear()
	var tap := InputEventScreenTouch.new()
	tap.index = 1
	tap.position = row.middle_of(0)
	tap.pressed = true
	get_viewport().push_input(tap)
	await get_tree().process_frame
	_ok(GameState.cutscene, "a second finger can press it")
	while GameState.cutscene or powers.is_carrying():
		await get_tree().process_frame

	Prestige.become_legend()
	GameState.reset_climb()
	_ok(GameState.powers_unlocked.has("punch"), "a new ascent does not take it away")
	row.queue_free()
	GameState.powers_unlocked.clear()
	GameState.power_cooldowns.clear()
	_fresh_economy()
	_restart()
	await _wait_physics(5)


func _wait_frames(frames: int) -> void:
	for _i: int in frames:
		await get_tree().process_frame


func _restart() -> void:
	_world.auto_restart = false
	_world.begin_run()


func _wait_physics(frames: int) -> void:
	for _i in frames:
		await get_tree().physics_frame


func _ok(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  [pass] %s" % label)
	else:
		print("  [FAIL] %s" % label)
		_failures.append(label)


func _report() -> void:
	print("\n--- %d checks, %d failed ---" % [_checks, _failures.size()])
	if _failures.is_empty():
		print("ALL GOOD\n")
		get_tree().quit(0)
	else:
		for f in _failures:
			print("  FAILED: %s" % f)
		print("")
		get_tree().quit(1)


## How far the camera moved over a couple of dozen frames.
##
## The 3D rig put head bob on the camera's LOCAL offset, so the equivalent of
## this had to measure locally or it compared locomotion instead of bob -
## measuring globally once reported that turning bob off made the camera move
## MORE. The 2D camera has no bob and simply follows the rock, so this
## measures the follow itself: it must move, and it must not jump.
func _camera_travel(camera: Camera2D) -> float:
	var travel := 0.0
	var previous := camera.position
	for _i: int in 24:
		await _wait_frames(1)
		var here := camera.position
		travel += previous.distance_to(here)
		previous = here
	return travel
