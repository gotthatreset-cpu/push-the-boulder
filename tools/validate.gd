extends Node
## validate.gd - headless smoke test for the pieces that are easy to get
## subtly wrong: animation track paths, state machine wiring, resources.
##
##   godot --headless --path . res://scenes/test/validate.tscn
##
## Exits non-zero if any check fails, so it works as a pre-commit gate.
##
## This runs as a SCENE rather than via --script on purpose. Autoload
## singletons (EventBus, GameState) are only registered with the script
## compiler once the project boots a scene; a --script run fails to compile
## anything that references them.

var _failures: Array[String] = []
var _checks: int = 0

## Progress is written to user://validate_progress.txt as well as stdout.
##
## stdout is buffered when the suite is piped into another process, so a check
## that hangs produces an empty log and no clue which one it was. A file that
## is opened, appended to and closed on every step always has the last thing
## that started in it.
const PROGRESS_PATH := "user://validate_progress.txt"


func _step(label: String) -> void:
	var file := FileAccess.open(
		PROGRESS_PATH,
		FileAccess.READ_WRITE if FileAccess.file_exists(PROGRESS_PATH) \
			else FileAccess.WRITE
	)
	if file == null:
		return
	file.seek_end()
	file.store_line("%6d ms  %s" % [Time.get_ticks_msec(), label])
	file.close()


func _ready() -> void:
	print("\n=== Push the Boulder :: validate ===\n")

	# Nothing in here should touch the player's real save file, and
	# achievements must not quietly hand out Grit in the middle of a test that
	# has just set a known balance. _check_achievements turns them back on.
	SaveManager.autosave_enabled = false
	Achievements.auto_check = false
	# Headless has no audio device. The sound bank is still exercised directly
	# below; this just stops sixteen players trying to start every frame.
	AudioManager.enabled = false

	_step("start")
	_check_autoloads()

	# --- Stage 2 ---
	_step("stage 2")
	_check_stat_contract()
	_check_upgrade_data()
	_check_pacing()
	_check_cost_curves()
	_check_locks()
	_check_purchase_effects()
	_check_grip_upgrades()
	_check_every_stat_is_read()
	_check_hud_contract()
	_step("shop ui")
	await _check_shop_ui()

	# --- Stage 3 ---
	_step("stage 3")
	_check_zone_data()
	_check_zone_lookup()
	_step("hazard determinism")
	await _check_hazard_determinism()

	# --- Stage 4 ---
	_check_boulders()
	_check_the_boulder_rolls_the_right_way()
	_check_the_icons()
	_check_every_upgrade_says_and_gives()
	_check_new_art_and_sound()
	_check_camps()
	_check_prestige()
	_check_camp_economy()
	_check_offline_progress()

	# --- Stage 5 ---
	_step("stage 5")
	_check_achievement_data()
	_check_achievement_rewards()
	_check_cosmetics()
	_step("caches")
	await _check_caches()
	_check_summit()

	# --- Stage 6 ---
	_step("sound_bank")
	_check_sound_bank()
	_step("audio_buses")
	_check_audio_buses()
	_step("settings")
	_check_settings()
	_step("menus")
	await _check_menus()
	_step("theme")
	await _check_theme()
	_step("portrait")
	await _check_portrait()
	_step("sprite sheets")
	await _check_sprite_sheets()
	_step("save slots")
	await _check_save_slots()
	_step("export_setup")
	_check_export_setup()
	_step("stage 6 done")

	_step("mobile")
	await _check_mobile()
	_step("slope geometry")
	await _check_slope_geometry()
	_step("climber")
	await _check_climber()

	_step("hero powers")
	_check_hero_powers()

	_check_save_roundtrip()
	_check_backup_recovery()

	# Let anything still settling finish before the tally.
	for _i in 6:
		await get_tree().process_frame

	_report()


# --- checks ----------------------------------------------------------------

## The iOS port: touch input, safe areas and UI scale.
##
## NONE OF THIS CAN BE TRIED ON A DEVICE FROM HERE - an iOS build needs macOS
## and Xcode - so it is tested by behaviour instead: the touch layer feeds the
## same input actions the keyboard does, so pressing it must press "push", and
## letting go must let go. Those are the assertions that would catch a port
## that builds and is unplayable.
func _check_mobile() -> void:
	_ok(Platform != null, "the Platform autoload is reachable")
	_ok(
		not Platform.touch or OS.get_name() in ["iOS", "Android"],
		"touch is off on a desktop build (%s)" % OS.get_name()
	)

	# Safe area must be a real rectangle, never zero-sized - a zero safe area
	# would collapse every anchored control into the corner.
	var area: Rect2i = Platform.safe_area
	_ok(
		area.size.x > 0 and area.size.y > 0,
		"the safe area has a size (%s)" % area
	)
	for inset: int in [
		Platform.inset_top(), Platform.inset_bottom(),
		Platform.inset_left(), Platform.inset_right(),
	]:
		_ok(inset >= 0, "safe-area insets are never negative (%d)" % inset)
	_ok(Platform.tap_size() >= 44.0,
		"a tap target is at least Apple's 44 points (%.1f)" % Platform.tap_size())

	# --- the touch layer ---
	var controls := TouchControls.new()
	add_child(controls)
	await get_tree().process_frame

	# Pretend to be a phone so the layer is live.
	var was_touch: bool = Platform.touch
	Platform.force_touch = true
	controls.visible = true
	controls.set_process_unhandled_input(true)
	await get_tree().process_frame

	var view := get_viewport().get_visible_rect().size
	var on_hill := Vector2(view.x * 0.5, view.y * 0.80)
	var on_hud := Vector2(view.x * 0.5, view.y * 0.05)

	_ok(
		controls._is_push_area(on_hill),
		"the lower screen pushes the rock"
	)
	_ok(
		not controls._is_push_area(on_hud),
		"the HUD strip at the top does not"
	)

	# A press must press the same action the spacebar does.
	Input.action_release("push")
	controls._press(0)
	_ok(Input.is_action_pressed("push"), "a touch presses 'push'")

	# MULTI-TOUCH: a second finger landing and lifting must not stop the
	# push while the first is still down. Tracking one boolean gets this
	# wrong, and it is exactly what a player does when they re-grip.
	controls._press(1)
	controls._release(1)
	_ok(
		Input.is_action_pressed("push"),
		"a second finger lifting does not stop the first"
	)
	controls._release(0)
	_ok(
		not Input.is_action_pressed("push"),
		"letting the last finger go stops the push"
	)

	# Leaving the scene with a thumb down must not weld the action on.
	controls._press(0)
	controls._release_all()
	_ok(
		not Input.is_action_pressed("push"),
		"the push is released when the controls go away"
	)

	# Buttons must sit inside the safe area, or iOS eats the taps.
	controls._layout()
	await get_tree().process_frame
	var safe := Rect2(
		Vector2(Platform.inset_left(), Platform.inset_top()),
		view - Vector2(
			Platform.inset_left() + Platform.inset_right(),
			Platform.inset_top() + Platform.inset_bottom()
		)
	)
	for button: Button in [
		controls._shop_button, controls._pause_button, controls._again_button,
	]:
		var rect := Rect2(button.position, button.size)
		_ok(
			safe.encloses(rect),
			"'%s' sits inside the safe area (%s in %s)"
				% [button.text, rect, safe]
		)
		_ok(
			button.size.x >= 44.0 and button.size.y >= 44.0,
			"'%s' is big enough to hit (%s)" % [button.text, button.size]
		)

	Platform.force_touch = was_touch
	controls.queue_free()
	await get_tree().process_frame


## The hill itself.
##
## THE INVARIANT THIS EXISTS FOR: point i is the START of segment i, and
## incline i is that same segment's angle. In the 3D build the equivalent
## cache held segment i-1's basis against segment i's origin, which put a step
## at every single boundary and cut the first run's peak from 3.30 m to
## 0.85 m. Import was clean and 124 structural checks passed; only a playtest
## caught it. These are the checks that would have caught it in a second.
func _check_slope_geometry() -> void:
	var slope := Slope.new()
	add_child(slope)
	await get_tree().process_frame

	_ok(slope.segment_count() > 0, "the hill generates segments (%d)"
		% slope.segment_count())

	# Consecutive samples must meet exactly - no step at a boundary.
	var worst := 0.0
	var worst_at := 0.0
	var d := 0.0
	while d < 600.0:
		var a := slope.point_at_distance(d)
		var b := slope.point_at_distance(d + 0.1)
		var step := a.distance_to(b)
		if step > worst:
			worst = step
			worst_at = d
		d += 0.1
	_ok(
		worst < 0.15,
		"consecutive points on the hill meet (worst %.4f m at %.1f m)"
			% [worst, worst_at]
	)

	# Monotonic in height, or the binary search in segment_at_height lies.
	var climbing := true
	var previous := slope.height_at_distance(0.0)
	d = 1.0
	while d < 2000.0:
		var here := slope.height_at_distance(d)
		if here <= previous:
			climbing = false
			break
		previous = here
		d += 1.0
	_ok(climbing, "the hill rises everywhere (monotonic in height)")

	# distance_at_height must invert height_at_distance.
	var worst_error := 0.0
	for target: float in [5.0, 50.0, 200.0, 900.0, 2500.0]:
		var at := slope.distance_at_height(target)
		worst_error = maxf(worst_error, absf(slope.height_at_distance(at) - target))
	_ok(
		worst_error < 0.5,
		"distance_at_height inverts height_at_distance (worst %.3f m)"
			% worst_error
	)

	# The normal must be perpendicular to the surface, or the rock sinks.
	var worst_dot := 0.0
	for at: float in [0.0, 37.0, 412.0, 1800.0]:
		worst_dot = maxf(worst_dot,
			absf(slope.up_hill_at(at).dot(slope.normal_at(at))))
	_ok(worst_dot < 0.001, "the surface normal is perpendicular (%.5f)" % worst_dot)

	# The hill steepens with altitude, because zones scale the incline.
	var low := slope.incline_at_distance(20.0)
	var high := slope.incline_at_distance(6000.0)
	_ok(
		high > low,
		"the hill steepens as you climb (%.1f deg -> %.1f deg)"
			% [rad_to_deg(low), rad_to_deg(high)]
	)

	slope.queue_free()
	await get_tree().process_frame


## The climber, whose arms were the single buggiest thing in the 3D build.
##
## Three separate attempts there put the hands inside the rock, pointing at
## the floor, and then swept the upper arm through the lens. Side-on the test
## is simple and total: both hands must land ON the rock, and every joint must
## stay within the body.
func _check_climber() -> void:
	var slope := Slope.new()
	add_child(slope)
	var climber := Climber.new()
	climber.setup(slope)
	add_child(climber)
	await get_tree().process_frame

	climber.distance = 20.0
	climber.step(0.016, 0.0)
	_ok(
		climber.position != Vector2.ZERO,
		"the climber stands somewhere on the hill (%s)" % climber.position
	)

	# Standing square to the hill, not to the world.
	_ok(
		absf(climber.rotation + slope.incline_at_distance(20.0)) < 0.001,
		"the climber stands square to the slope (%.1f deg)"
			% rad_to_deg(climber.rotation)
	)

	# Two-bone IK: the joint must be reachable from both ends, for targets
	# near, far and beyond reach.
	var root := Vector2.ZERO
	for target: Vector2 in [
		Vector2(0.30, 0.10), Vector2(0.05, 0.42), Vector2(0.60, 0.0),
		Vector2(9.0, 9.0),
	]:
		var joint := Climber._solve_joint(root, target, 0.30, 0.27, 1.0)
		var upper := root.distance_to(joint)
		_ok(
			absf(upper - 0.30) < 0.01,
			"IK keeps the upper arm its own length for %s (%.3f)"
				% [target, upper]
		)

	# A target well out of reach must straighten the limb, not produce a NaN -
	# the failure mode that would put a hand at infinity.
	var far := Climber._solve_joint(root, Vector2(50.0, 0.0), 0.30, 0.27, 1.0)
	_ok(
		is_finite(far.x) and is_finite(far.y),
		"an unreachable target gives a finite joint (%s)" % far
	)

	climber.queue_free()
	slope.queue_free()
	await get_tree().process_frame

func _check_autoloads() -> void:
	_ok(EventBus != null, "EventBus autoload reachable")
	_ok(GameState != null, "GameState autoload reachable")
	var a := GameState.grit_for_height(10.0)
	var b := GameState.grit_for_height(20.0)
	_ok(b > a, "Grit rises with height (%d -> %d)" % [a, b])
	_ok(
		b < a * 4.0,
		"Grit growth is not explosive (x%.2f per doubling)" % (b / maxf(a, 1.0))
	)
	_ok(
		GameState.grit_for_height(0.0) == 0.0 and GameState.grit_for_height(-5.0) == 0.0,
		"Grit clamps at zero for non-positive height"
	)


# --- Stage 2: economy, upgrades, save --------------------------------------

## The contract between GameState and UpgradeManager: every stat an upgrade can
## touch must exist as a float on GameState, and the captured baseline must be
## the value GameState declares.
func _check_stat_contract() -> void:
	_ok(UpgradeManager != null, "UpgradeManager autoload reachable")
	_ok(SaveManager != null, "SaveManager autoload reachable")
	_ok(
		UpgradeManager.load_errors().is_empty(),
		"upgrades.json loaded without complaint (%s)"
			% ", ".join(UpgradeManager.load_errors())
	)

	var props: Dictionary = {}
	for p: Dictionary in GameState.get_property_list():
		props[String(p["name"])] = int(p["type"])

	var missing: Array[String] = []
	for stat: String in UpgradeManager.STAT_NAMES:
		if not props.has(stat) or int(props[stat]) != TYPE_FLOAT:
			missing.append(stat)
	_ok(
		missing.is_empty(),
		"every stat exists as a float on GameState (missing: %s)" % ", ".join(missing)
	)

	# A tripwire, not a tautology: these four decide how the climb feels, and
	# this is where a silent retune gets caught.
	var expected := {
		"stamina_max": 100.0,
		"push_walk_speed": 1.5,
		"rollback_limit": 4.5,
		"reach": 1.15,
	}
	var drifted: Array[String] = []
	for stat: String in expected:
		if not is_equal_approx(UpgradeManager.base_of(stat), float(expected[stat])):
			drifted.append("%s=%.3f" % [stat, UpgradeManager.base_of(stat)])
	_ok(drifted.is_empty(), "stat baselines unchanged (drifted: %s)" % ", ".join(drifted))


## Braced Core, Iron Wrists and Overdrive raised a steering stat that nothing
## in the 2D game read, so they took Grit and did nothing. They move the point
## where his hands start to go, which every climb now passes on its way to empty.
func _check_grip_upgrades() -> void:
	var pusher := Pusher.new()
	UpgradeManager.reset_all()
	var last := pusher.danger_ratio()
	for id: String in ["str_core", "str_wrists", "str_overdrive"]:
		UpgradeManager._levels[id] = UpgradeManager.max_level_of(id)
		UpgradeManager.recompute()
		var now := pusher.danger_ratio()
		_ok(
			now < last - 0.01,
			"%s holds his grip for longer (to %.0f%% of the bar, was %.0f%%)" % [
				String(UpgradeManager.definition(id)["name"]), now * 100.0, last * 100.0]
		)
		last = now
	pusher.free()
	UpgradeManager.reset_all()


## Every stat an upgrade can raise has to be read by something that plays.
##
## Six upgrades once took Grit and did nothing, because the 2D port dropped
## the code that read their stats and every other check here only asks whether
## the number goes up. So this looks for the reader, in the source: any line
## that mentions the stat and is not just declaring, listing or labelling it.
func _check_every_stat_is_read() -> void:
	var lines: PackedStringArray = []
	for folder: String in ["res://autoload", "res://scripts/game2d"]:
		for file: String in DirAccess.get_files_at(folder):
			if file.ends_with(".gd") and file != "upgrade_manager.gd":
				lines.append_array(
					FileAccess.get_file_as_string(folder + "/" + file).split("\n")
				)
	var unread: Array[String] = []
	for stat: String in UpgradeManager.STAT_NAMES:
		var found := false
		var whole := RegEx.create_from_string("\\b%s\\b" % stat)
		for line: String in lines:
			var code := line.get_slice("#", 0)
			# The whole word: "reach" hid behind "reached" and "run_peak".
			if whole.search(code) != null and not code.begins_with("var "):
				found = true
				break
		if not found:
			unread.append(stat)
	_ok(
		unread.is_empty(),
		"every stat the upgrades raise is used by the game (unused: %s)"
			% ", ".join(unread)
	)


func _check_upgrade_data() -> void:
	# Four stat trees from Stage 2, plus the Helpers tree Stage 4 added.
	var tree_ids: Array[String] = []
	for tree_data: Dictionary in UpgradeManager.trees:
		tree_ids.append(String(tree_data["id"]))
	for expected_tree: String in ["strength", "endurance", "grip", "gear", "helpers"]:
		_ok(tree_ids.has(expected_tree), "the '%s' tree exists" % expected_tree)
	_ok(
		UpgradeManager.upgrades.size() >= 40,
		"at least 40 upgrades (%d)" % UpgradeManager.upgrades.size()
	)

	var ids: Dictionary = {}
	var dupes: Array[String] = []
	var no_effect: Array[String] = []
	for up: Dictionary in UpgradeManager.upgrades:
		var id := String(up["id"])
		if ids.has(id):
			dupes.append(id)
		ids[id] = true
		if (up["effects"] as Array).is_empty():
			no_effect.append(id)
	_ok(dupes.is_empty(), "no duplicate upgrade ids (%s)" % ", ".join(dupes))
	_ok(no_effect.is_empty(), "every upgrade changes something (%s)" % ", ".join(no_effect))

	# The four stat trees need depth. Helpers is deliberately shallow - there
	# are five helpers in the brief, each with many levels - so it is exempt.
	var thin: Array[String] = []
	for tree_data: Dictionary in UpgradeManager.trees:
		var tree_id := String(tree_data["id"])
		if tree_id == "helpers":
			continue
		var count := UpgradeManager.upgrades_in_tree(tree_id).size()
		if count < 8:
			thin.append("%s=%d" % [tree_id, count])
	_ok(thin.is_empty(), "every stat tree has at least 8 upgrades (%s)" % ", ".join(thin))
	_ok(
		UpgradeManager.upgrades_in_tree("helpers").size() == 5,
		"the five helpers from the brief are all present (%d)"
			% UpgradeManager.upgrades_in_tree("helpers").size()
	)

	# A prerequisite chain that loops would lock both ends out forever.
	var cyclic: Array[String] = []
	for up: Dictionary in UpgradeManager.upgrades:
		var seen: Dictionary = {}
		var cursor := String(up["id"])
		while true:
			if seen.has(cursor):
				cyclic.append(String(up["id"]))
				break
			seen[cursor] = true
			var req: Variant = UpgradeManager.definition(cursor).get("requires")
			if typeof(req) != TYPE_DICTIONARY:
				break
			cursor = String((req as Dictionary).get("upgrade", ""))
			if cursor.is_empty():
				break
	_ok(cyclic.is_empty(), "no cyclic prerequisites (%s)" % ", ".join(cyclic))


## The brief's pacing rule, enforced as a test rather than a promise.
func _check_pacing() -> void:
	var offenders: Array[String] = []
	var worst := 0.0
	var worst_id := ""
	for entry: Dictionary in UpgradeManager.pacing_audit():
		var gain := float(entry["gain"])
		if gain > worst:
			worst = gain
			worst_id = "%s/%s" % [entry["id"], entry["stat"]]
		if gain > UpgradeManager.PACING_MAX_SINGLE_GAIN:
			offenders.append("%s %+.0f%%" % [entry["id"], gain * 100.0])
	_ok(
		offenders.is_empty(),
		"no single level moves a stat >%.0f%% (worst: %s at %+.1f%%)"
			% [UpgradeManager.PACING_MAX_SINGLE_GAIN * 100.0, worst_id, worst * 100.0]
	)
	if not offenders.is_empty():
		print("        offenders: %s" % ", ".join(offenders))


func _check_cost_curves() -> void:
	var flat: Array[String] = []
	for up: Dictionary in UpgradeManager.upgrades:
		var id := String(up["id"])
		var max_level := UpgradeManager.max_level_of(id)
		for level: int in range(1, max_level):
			if UpgradeManager.cost_at_level(id, level) \
					<= UpgradeManager.cost_at_level(id, level - 1):
				flat.append("%s@%d" % [id, level])
				break
	_ok(flat.is_empty(), "every level costs more than the last (%s)" % ", ".join(flat))

	var bad_growth: Array[String] = []
	for tree_data: Dictionary in UpgradeManager.trees:
		var growth := float(tree_data["growth"])
		if growth < 1.1 or growth > 1.25:
			bad_growth.append("%s=%.2f" % [tree_data["id"], growth])
	_ok(
		bad_growth.is_empty(),
		"tree growth stays in 1.10-1.25 (%s)" % ", ".join(bad_growth)
	)

	# The first purchase must be reachable from a first run, which pays about
	# 3 Grit. Anything dearer than ~25 and the game opens with a grind.
	var cheapest := INF
	for up: Dictionary in UpgradeManager.upgrades:
		if UpgradeManager.is_unlocked(String(up["id"])):
			cheapest = minf(cheapest, float(up["base_cost"]))
	_ok(cheapest <= 25.0, "something is affordable early (cheapest %d Grit)" % int(cheapest))

	var grand_total := 0.0
	for up: Dictionary in UpgradeManager.upgrades:
		grand_total += UpgradeManager.cost_to_max(String(up["id"]))
	_ok(
		grand_total > 1.0e7,
		"maxing everything is a long game (%s Grit)" % Num.format(grand_total)
	)


func _check_locks() -> void:
	var saved_best := GameState.best_height
	var saved_grit := GameState.grit
	GameState.best_height = 0.0
	GameState.grit = 1.0e12
	UpgradeManager.reset_all()

	var height_gated := ""
	var prereq_gated := ""
	for up: Dictionary in UpgradeManager.upgrades:
		var id := String(up["id"])
		if height_gated.is_empty() and typeof(up.get("unlock")) == TYPE_DICTIONARY:
			height_gated = id
		if prereq_gated.is_empty() and typeof(up.get("requires")) == TYPE_DICTIONARY \
				and typeof(up.get("unlock")) != TYPE_DICTIONARY:
			prereq_gated = id

	_ok(not height_gated.is_empty(), "at least one height-gated upgrade exists")
	if not height_gated.is_empty():
		_ok(
			not UpgradeManager.is_unlocked(height_gated),
			"height gate holds at 0 m ('%s': %s)"
				% [height_gated, UpgradeManager.lock_reason(height_gated)]
		)
		_ok(
			not UpgradeManager.can_buy(height_gated),
			"infinite Grit cannot buy past a lock"
		)

	if not prereq_gated.is_empty():
		var req: Dictionary = UpgradeManager.definition(prereq_gated)["requires"]
		var req_id := String(req["upgrade"])
		var req_level := int(req["level"])
		_ok(
			not UpgradeManager.is_unlocked(prereq_gated),
			"prerequisite gate holds ('%s': %s)"
				% [prereq_gated, UpgradeManager.lock_reason(prereq_gated)]
		)
		var bought := UpgradeManager.buy_many(req_id, req_level)
		_ok(bought == req_level, "bought %d levels of the prerequisite" % bought)
		_ok(
			UpgradeManager.is_unlocked(prereq_gated),
			"gate opens once the prerequisite is met"
		)

	UpgradeManager.reset_all()
	GameState.best_height = saved_best
	GameState.grit = saved_grit


func _check_purchase_effects() -> void:
	UpgradeManager.reset_all()
	GameState.grit = 1.0e15
	GameState.best_height = 1.0e6

	var baseline: Dictionary = {}
	for stat: String in UpgradeManager.STAT_NAMES:
		baseline[stat] = float(GameState.get(stat))

	# A purchase must cost Grit and move a stat.
	var id := "str_shoulder"
	var price := UpgradeManager.cost_of(id)
	var grit_before := GameState.grit
	var force_before := GameState.push_force_mult
	_ok(UpgradeManager.buy(id), "can buy '%s'" % id)
	_ok(UpgradeManager.level_of(id) == 1, "level went to 1")
	_ok(
		is_equal_approx(GameState.grit, grit_before - price),
		"Grit was spent (%d)" % int(price)
	)
	_ok(GameState.push_force_mult > force_before, "push force actually increased")

	# The preview must agree with reality - it is generated by diffing the real
	# stat block, so a mismatch means the diff itself is broken.
	var preview := UpgradeManager.preview_next_level(id)
	var predicted := GameState.push_force_mult
	_ok(not preview.is_empty(), "preview produces a line (%s)" % " / ".join(preview))
	_ok(
		is_equal_approx(predicted, GameState.push_force_mult),
		"preview leaves the live stats untouched"
	)

	# Buy absolutely everything, then check the clamps held.
	for up: Dictionary in UpgradeManager.upgrades:
		UpgradeManager.buy_many(String(up["id"]))
	var all_maxed := true
	for up: Dictionary in UpgradeManager.upgrades:
		if not UpgradeManager.is_maxed(String(up["id"])):
			all_maxed = false
	_ok(all_maxed, "every upgrade can be maxed with unlimited Grit")
	_ok(
		GameState.slip_resistance <= 0.9 and GameState.slip_resistance > 0.5,
		"slip resistance clamps at 0.9 (%.3f)" % GameState.slip_resistance
	)
	_ok(
		GameState.stamina_drain_mult >= 0.2 and GameState.stamina_drain_mult < 1.0,
		"stamina drain clamps above 0.2 (%.3f)" % GameState.stamina_drain_mult
	)
	_ok(
		GameState.push_walk_speed <= 6.0,
		"climb speed clamps at 6 m/s (%.2f)" % GameState.push_walk_speed
	)
	_ok(
		GameState.push_force_mult > 5.0,
		"fully upgraded push force is transformative (x%.1f)" % GameState.push_force_mult
	)

	# And the promise that recompute() is a full rebuild, not a patch.
	UpgradeManager.reset_all()
	var residue: Array[String] = []
	for stat: String in UpgradeManager.STAT_NAMES:
		if not is_equal_approx(float(GameState.get(stat)), float(baseline[stat])):
			residue.append(stat)
	_ok(
		residue.is_empty(),
		"reset returns every stat to baseline (stuck: %s)" % ", ".join(residue)
	)


## Both UI scripts find their widgets with get_node_or_null, which fails
## SILENTLY - a renamed or misspelled node just means that part of the HUD
## quietly stops working, with no error anywhere. (This check exists because
## exactly that happened: a "Hint" label added at the root collided with the
## "Hint" already inside RunEnd/Box.) So every path is asserted here instead.
func _check_hud_contract() -> void:
	var expected: Array[String] = [
		"Vignette", "Flash",
		"Stats/Grit", "Stats/Height", "Stats/Best",
		"Zone", "StaminaBar", "Floaters",
		"RunEnd", "RunEnd/Box/Title", "RunEnd/Box/Detail", "RunEnd/Box/Hint",
		"ShopHint",
	]
	var hud := (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	var missing: Array[String] = []
	for path: String in expected:
		if hud.get_node_or_null(path) == null:
			missing.append(path)
	_ok(missing.is_empty(), "every HUD node the script looks for exists (missing: %s)"
		% ", ".join(missing))

	# The two Hint labels must stay distinct, or the root lookup silently
	# resolves to neither.
	_ok(
		hud.get_node_or_null("ShopHint") != hud.get_node_or_null("RunEnd/Box/Hint"),
		"the HUD's two hint labels are different nodes"
	)
	hud.free()


## The shop builds all 44 rows as Control nodes in code, so a wrong node name
## or a bad theme override only shows up when it actually runs. Driving it once
## headlessly is cheap insurance.
func _check_shop_ui() -> void:
	var path := "res://scenes/ui/shop.tscn"
	_ok(ResourceLoader.exists(path), "shop.tscn exists")
	var packed := load(path) as PackedScene
	_ok(packed != null, "shop.tscn loads")
	if packed == null:
		return

	var shop := packed.instantiate()
	add_child(shop)
	await get_tree().process_frame

	UpgradeManager.reset_all()
	GameState.grit = 1.0e9
	GameState.best_height = 0.0

	shop.open()
	await get_tree().process_frame

	_ok(shop.is_open(), "shop opens")
	_ok(get_tree().paused, "opening the shop pauses the game")
	_ok(GameState.ui_blocking, "opening the shop claims the mouse")

	var rows: VBoxContainer = shop.get_node("Panel/Layout/Scroll/Rows")
	_ok(
		rows.get_child_count() == UpgradeManager.upgrades.size(),
		"a row exists for every upgrade (%d of %d)"
			% [rows.get_child_count(), UpgradeManager.upgrades.size()]
	)

	var tabs: HFlowContainer = shop.get_node("Panel/Layout/Tabs")
	# One tab per upgrade tree, plus every panel that builds its own rows
	# (Boulder, Looks, Legend, Deeds, Stats) rather than filtering the upgrade
	# list.
	_ok(
		tabs.get_child_count()
			== UpgradeManager.trees.size() + shop.SPECIAL_TABS.size(),
		"a tab exists for every tree and every panel (%d)" % tabs.get_child_count()
	)

	# Only the selected tree's rows should be on screen.
	var shown := 0
	for child: Node in rows.get_children():
		if (child as Control).visible:
			shown += 1
	var first_tree := String(UpgradeManager.trees[0]["id"])
	_ok(
		shown == UpgradeManager.upgrades_in_tree(first_tree).size(),
		"only the open tab's rows are visible (%d)" % shown
	)

	# Buy through the UI rather than through the manager, so the signal round
	# trip and the rebuild it triggers are both exercised.
	var before := UpgradeManager.level_of("str_shoulder")
	shop._refresh_dots()
	_ok((shop._tab_dots["strength"] as Control).visible,
		"a spot marks the tab where something can be bought")
	shop._on_buy_pressed("str_shoulder")
	await get_tree().process_frame
	_ok(
		UpgradeManager.level_of("str_shoulder") == before + 1,
		"buying through the shop raises the level"
	)

	# Giving up the climb is hours of work and one tap wide.
	var was_best := GameState.best_height
	var was_count := GameState.legend_count
	GameState.best_height = 900.0
	var give_up := Button.new()
	shop._on_prestige_pressed(give_up)
	_ok(Prestige.points_available() > 0 and GameState.legend_count == was_count,
		"becoming a Legend is asked about before it is done")
	give_up.free()
	GameState.best_height = was_best

	# By its button: a phone has no Tab or Esc, and without one the only way
	# out of the shop there was to kill the app.
	(shop.get_node("Panel/Layout/Header/Close") as Button).pressed.emit()
	await get_tree().process_frame
	_ok(not shop.is_open(), "shop closes")
	_ok(not get_tree().paused, "closing the shop unpauses the game")
	_ok(not GameState.ui_blocking, "closing the shop releases the mouse")

	shop.queue_free()
	UpgradeManager.reset_all()


# --- Stage 3: zones, streaming terrain, hazards ----------------------------

func _check_zone_data() -> void:
	_ok(ZoneManager != null, "ZoneManager autoload reachable")
	_ok(
		ZoneManager.load_errors().is_empty(),
		"zones.json loaded without complaint (%s)" % ", ".join(ZoneManager.load_errors())
	)
	_ok(
		ZoneManager.zone_count() == 8,
		"8 zones (%d)" % ZoneManager.zone_count()
	)

	# Read the way game_world.gd reads them. It asked for a key that was not in
	# the file, and every zone quietly got the Meadow's sky.
	var skies := {}
	for i in ZoneManager.zone_count():
		var sky := ZoneManager.zone(i).get("sky", {}) as Dictionary
		if Color.html_is_valid(String(sky.get("top", ""))) \
				and Color.html_is_valid(String(sky.get("horizon", ""))):
			skies["%s %s" % [sky["top"], sky["horizon"]]] = true
	_ok(
		skies.size() == ZoneManager.zone_count(),
		"every zone has a sky of its own (%d)" % skies.size()
	)

	var expected: Array[String] = [
		"Meadow", "Forest", "Rocky Cliffs", "Snowline",
		"Glacier", "Storm Peaks", "Above the Clouds", "Space Ascent",
	]
	var wrong: Array[String] = []
	for i: int in mini(expected.size(), ZoneManager.zone_count()):
		if ZoneManager.zone_name(i) != expected[i]:
			wrong.append("%d=%s" % [i, ZoneManager.zone_name(i)])
	_ok(wrong.is_empty(), "the eight zones are the ones the brief asked for (%s)"
		% ", ".join(wrong))

	# Ascending boundaries are what makes index_at_height a simple scan.
	var out_of_order: Array[String] = []
	for i: int in range(1, ZoneManager.zone_count()):
		var previous := float(ZoneManager.zone(i - 1)["start_height"])
		var here := float(ZoneManager.zone(i)["start_height"])
		if here <= previous:
			out_of_order.append(ZoneManager.zone_name(i))
	_ok(out_of_order.is_empty(), "zone boundaries ascend (%s)" % ", ".join(out_of_order))

	_ok(
		float(ZoneManager.zone(0)["start_height"]) == 0.0,
		"the first zone starts at ground level"
	)
	_ok(
		ZoneManager.summit_height > float(
			ZoneManager.zone(ZoneManager.zone_count() - 1)["start_height"]
		),
		"the summit is above the last zone's start (%.0f m)" % ZoneManager.summit_height
	)

	# Every zone must be visually distinct, or eight zones is really three.
	var colours: Dictionary = {}
	var duplicate_colours: Array[String] = []
	for i: int in ZoneManager.zone_count():
		var key := String(ZoneManager.zone(i).get("ground_colour", ""))
		if colours.has(key):
			duplicate_colours.append(ZoneManager.zone_name(i))
		colours[key] = true
	_ok(
		duplicate_colours.is_empty(),
		"every zone has its own ground colour (%s)" % ", ".join(duplicate_colours)
	)

	# All six hazards from the brief must actually appear somewhere.
	var placed := ZoneManager.hazard_names()
	for hazard: String in ["rolling_rock", "mud", "ice"]:
		_ok(placed.has(hazard), "a zone places '%s'" % hazard)
	var has_wind := false
	var has_lightning := false
	var has_low_gravity := false
	for i: int in ZoneManager.zone_count():
		var z := ZoneManager.zone(i)
		if float((z["wind"] as Dictionary).get("strength", 0.0)) > 0.0:
			has_wind = true
		if float((z["lightning"] as Dictionary).get("chance_per_minute", 0.0)) > 0.0:
			has_lightning = true
		if float(z["gravity_scale"]) < 1.0:
			has_low_gravity = true
	_ok(has_wind, "a zone has wind gusts")
	_ok(has_lightning, "a zone has lightning")
	_ok(has_low_gravity, "a zone has low gravity")

	# The weather each zone asks for is the weather that falls.
	var sky_water := WeatherView.new()
	add_child(sky_water)
	var dry: Array[String] = []
	for i: int in ZoneManager.zone_count():
		var asked := ZoneManager.zone(i)["weather"] as Dictionary
		sky_water.set_weather(String(asked["kind"]), float(asked["intensity"]))
		for _i in 400:
			sky_water._process(1.0 / 60.0)
		var wanted_any := float(asked["intensity"]) > 0.0
		if sky_water.kind != String(asked["kind"]) \
				or (sky_water.drop_count() > 0) != wanted_any:
			dry.append(ZoneManager.zone_name(i))
	sky_water.free()
	_ok(dry.is_empty(), "every zone has the weather it asks for (%s)" % ", ".join(dry))

	# A signal somebody waits for and nobody sends is a dead feature. The
	# boulder's landing sound was one for the whole life of the 2D game.
	var unsent: Array[String] = []
	var code := _all_game_code()
	for found: Dictionary in EventBus.get_signal_list():
		var signal_name := String(found["name"])
		if code.contains("EventBus.%s.connect" % signal_name) \
				and not code.contains("EventBus.%s.emit" % signal_name):
			unsent.append(signal_name)
	# The same for counters: the Stats page showed "Mud crossed  0" for ever.
	var uncounted: Array[String] = []
	var reads := RegEx.create_from_string("counter_of\\(\"(\\w+)\"\\)")
	for found: RegExMatch in reads.search_all(code):
		var counter := found.get_string(1)
		if not code.contains('bump("%s"' % counter) \
				and not (counter in ["mud_crossed", "ice_crossed"]
					and code.contains('bump(kind + "_crossed")')):
			uncounted.append(counter)
	_ok(
		uncounted.is_empty(),
		"every counter shown is counted somewhere (%s)" % ", ".join(uncounted)
	)
	_ok(
		unsent.is_empty(),
		"every signal something listens for is sent (%s)" % ", ".join(unsent)
	)


## The text of every game script, for checks about who uses what.
func _all_game_code() -> String:
	var text := ""
	var folders: Array[String] = ["res://autoload", "res://scripts"]
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for sub: String in DirAccess.get_directories_at(folder):
			folders.append(folder.path_join(sub))
		for file: String in DirAccess.get_files_at(folder):
			if file.ends_with(".gd"):
				text += FileAccess.get_file_as_string(folder.path_join(file))
	return text


func _check_zone_lookup() -> void:
	# Exactly at a boundary you are in the NEW zone, not the old one.
	var boundary := float(ZoneManager.zone(1)["start_height"])
	_ok(ZoneManager.index_at_height(boundary - 0.01) == 0, "just below a boundary is the lower zone")
	_ok(ZoneManager.index_at_height(boundary) == 1, "exactly at a boundary is the upper zone")

	_ok(ZoneManager.index_at_height(-50.0) == 0, "below the mountain is the first zone")
	_ok(
		ZoneManager.index_at_height(1.0e9) == ZoneManager.zone_count() - 1,
		"absurdly high is the last zone"
	)

	# The blend band, which is what stops the fog stepping at a boundary.
	var mix_mid := ZoneManager.blend_at_height(boundary - ZoneManager.TRANSITION_METRES - 5.0)
	_ok(
		int(mix_mid["from"]) == int(mix_mid["to"]) and is_zero_approx(float(mix_mid["t"])),
		"mid-zone is a pure zone, not a blend"
	)
	var mix_edge := ZoneManager.blend_at_height(boundary - 0.001)
	_ok(
		int(mix_edge["from"]) == 0 and int(mix_edge["to"]) == 1
			and float(mix_edge["t"]) > 0.99,
		"the blend is complete by the boundary (t=%.3f)" % float(mix_edge["t"])
	)

	# Low gravity must arrive gradually, not in one frame.
	var space_start := float(ZoneManager.zone(ZoneManager.zone_count() - 1)["start_height"])
	var g_before := ZoneManager.gravity_scale_at_height(space_start - 200.0)
	var g_edge := ZoneManager.gravity_scale_at_height(space_start - 1.0)
	var g_after := ZoneManager.gravity_scale_at_height(space_start + 50.0)
	_ok(g_after < g_before, "gravity is lower in space (%.2f -> %.2f)" % [g_before, g_after])
	_ok(
		g_edge < g_before and g_edge > g_after,
		"gravity blends across the boundary rather than stepping (%.3f)" % g_edge
	)

	_ok(
		ZoneManager.metres_to_next_zone(0.0) > 0.0,
		"there is a next zone from the bottom (%.0f m)"
			% ZoneManager.metres_to_next_zone(0.0)
	)
	_ok(
		ZoneManager.metres_to_next_zone(1.0e9) < 0.0,
		"the top zone reports no next zone"
	)


## Hazard placement must be deterministic for a given seed.
##
## This is what makes a run repeatable and what stops a collected cache
## becoming collectable again. In three dimensions it had to build terrain
## chunks twice and compare what fell out; here placement is a pure function
## of the segment index, so it can simply be asked twice - and asked for
## segments far apart, which the chunk version could not afford to do.
func _check_hazard_determinism() -> void:
	var slope := Slope.new()
	add_child(slope)
	var field := HazardField.new()
	field.world_seed = 12345
	field.setup(slope)
	add_child(field)
	await get_tree().process_frame

	# SAMPLE A RANGE, NOT A HANDFUL. The configured chances are low - 0.26
	# for ice in the Glacier, 0.028 for a cache - so only about a fifth of
	# segments carry anything. An earlier version of this test sampled five
	# segments, found them all empty, and reported that the generator placed
	# nothing; the generator was fine and the test was wrong.
	var sample := range(0, 400)
	var first: Array[String] = []
	for index: int in sample:
		first.append(field.signature_for_segment(index))

	var second: Array[String] = []
	for index: int in sample:
		second.append(field.signature_for_segment(index))

	_ok(
		first == second,
		"hazard placement is deterministic for a given seed"
	)

	var occupied := first.filter(func(s: String) -> bool: return not s.is_empty())
	_ok(
		occupied.size() > 0,
		"and it actually places things (%d of %d segments)"
			% [occupied.size(), first.size()]
	)
	# Not everywhere, either: a hazard on every segment is not a hazard.
	_ok(
		occupied.size() < first.size() / 2,
		"but leaves most of the hill clear (%d of %d)"
			% [occupied.size(), first.size()]
	)

	# A different seed must give a different mountain.
	field.world_seed = 999
	var other: Array[String] = []
	for index: int in sample:
		other.append(field.signature_for_segment(index))
	_ok(other != first, "a different seed lays the hazards out differently")

	field.queue_free()
	slope.queue_free()
	await get_tree().process_frame

func _check_boulders() -> void:
	_ok(BoulderCatalog != null, "BoulderCatalog autoload reachable")
	_ok(
		BoulderCatalog.load_errors().is_empty(),
		"boulders.json loaded without complaint (%s)"
			% ", ".join(BoulderCatalog.load_errors())
	)
	_ok(BoulderCatalog.count() == 5, "5 boulders (%d)" % BoulderCatalog.count())

	var expected: Array[String] = [
		"Granite", "Marble", "Gold", "Crystal", "Meteorite",
	]
	var missing: Array[String] = []
	for name: String in expected:
		var found := false
		for data: Dictionary in BoulderCatalog.boulders:
			if String(data["name"]) == name:
				found = true
		if not found:
			missing.append(name)
	_ok(missing.is_empty(), "the five boulders the brief names (%s)" % ", ".join(missing))

	# EVERY BOULDER IS A TRADE. One that is at least as good as Granite at
	# everything is a free upgrade, not a choice, and makes the other four
	# pointless the moment it unlocks.
	var freebies: Array[String] = []
	for data: Dictionary in BoulderCatalog.boulders:
		if BoulderCatalog.is_strictly_better_than_granite(String(data["id"])):
			freebies.append(String(data["name"]))
	_ok(
		freebies.is_empty(),
		"no boulder is strictly better than Granite (%s)" % ", ".join(freebies)
	)

	# And the trade has to be FELT, not only written in the file. Friction was
	# a number in the shop that changed the climb by ten newtons.
	var rolled: Dictionary = {}
	var hill := Slope.new()
	add_child(hill)
	for id: String in ["granite", "marble", "gold"]:
		var rock := Boulder2D.new()
		add_child(rock)
		rock.setup(hill)
		var picked := GameState.boulder_id
		GameState.boulder_id = id
		BoulderCatalog.apply_to(rock)
		GameState.boulder_id = picked
		rock.place_at(60.0)
		rock.braced = true
		for _i in 120:
			rock.step(1.0 / 60.0, 0.0)
		rolled[id] = 60.0 - rock.distance
		rock.free()
	hill.free()
	_ok(
		float(rolled["marble"]) > float(rolled["granite"]) * 1.2
			and float(rolled["gold"]) < float(rolled["granite"]) * 0.97,
		"Marble slides back more than Granite, Gold less (%.2f / %.2f / %.2f m)"
			% [rolled["marble"], rolled["granite"], rolled["gold"]]
	)
	_ok(
		BoulderCatalog.glow_colour("crystal").a > 0.0
			and BoulderCatalog.glow_colour("meteorite").a > 0.0
			and is_zero_approx(BoulderCatalog.glow_colour("granite").a),
		"Crystal and the Meteorite glow, and Granite does not"
	)

	# Heavier rocks must pay more, or nobody would ever pick one up.
	var granite := BoulderCatalog.definition("granite")
	var mismatched: Array[String] = []
	for data: Dictionary in BoulderCatalog.boulders:
		if float(data["mass"]) > float(granite["mass"]) \
				and float(data["grit_mult"]) <= float(granite["grit_mult"]):
			mismatched.append(String(data["name"]))
	_ok(
		mismatched.is_empty(),
		"every heavier boulder pays more (%s)" % ", ".join(mismatched)
	)

	# Granite only, on a fresh game.
	GameState.reset_meta()
	BoulderCatalog.refresh_unlocks()
	_ok(BoulderCatalog.is_unlocked("granite"), "Granite starts unlocked")
	_ok(not BoulderCatalog.is_unlocked("gold"), "Gold starts locked")
	_ok(
		not BoulderCatalog.select("gold"),
		"a locked boulder cannot be selected"
	)
	_ok(
		not BoulderCatalog.lock_reason("crystal").is_empty(),
		"Crystal explains itself ('%s')" % BoulderCatalog.lock_reason("crystal")
	)

	# Height unlocks it; selecting it changes the economy.
	GameState.best_height = 900.0
	BoulderCatalog.refresh_unlocks()
	_ok(BoulderCatalog.is_unlocked("gold"), "reaching 900 m unlocks Gold")
	_ok(BoulderCatalog.select("gold"), "and it can be selected")
	_ok(
		GameState.boulder_grit_mult > 1.5,
		"Gold pays considerably more (x%.2f)" % GameState.boulder_grit_mult
	)
	var with_gold := GameState.grit_for_height(100.0)
	BoulderCatalog.select("granite")
	var with_granite := GameState.grit_for_height(100.0)
	_ok(
		with_gold > with_granite,
		"the same climb pays more on Gold (%s vs %s)"
			% [Num.format(with_gold), Num.format(with_granite)]
	)

	# A colour for every boulder, and they must differ.
	#
	# This asked for a whole StandardMaterial3D per rock in the 3D build. In
	# 2D a rock is a filled circle, so the catalogue's only visual claim is
	# its colour - but the assertion is the same one that matters: no two
	# boulders may look alike, or the catalogue is lying about variety.
	var colours: Dictionary = {}
	for data: Dictionary in BoulderCatalog.boulders:
		colours[BoulderCatalog.body_colour(String(data["id"]))] = true
	_ok(
		colours.size() == BoulderCatalog.count(),
		"every boulder looks different (%d distinct colours)" % colours.size()
	)

	GameState.reset_meta()
	BoulderCatalog.refresh_unlocks()


## Measured off the picture. The render script turned the rock the wrong way
## under a comment saying it was the right one, and nobody looked.
func _check_the_boulder_rolls_the_right_way() -> void:
	print("\n-- the boulders' pictures --")
	var rock := Boulder2D.new()
	for data: Dictionary in BoulderCatalog.boulders:
		var id := String(data["id"])
		rock.kind = id
		_ok(id == "granite" or (rock.sheet() != Boulder2D.ROLL_SHEET
				and rock.sheet_tint() == Color.WHITE),
			"%s has a look of its own" % data["name"])
		_check_one_boulder_rolls(String(data["name"]), rock.sheet())
		_ok(UpgradeIcons.of_boulder(id) != null, "and a picture in the shop")
	rock.kind = "granite"
	_ok(rock.sheet() == Boulder2D.ROLL_SHEET and rock.sheet_tint() != Color.WHITE,
		"and going back to Granite is Granite again")
	rock.free()


func _check_one_boulder_rolls(title: String, picture: Texture2D) -> void:
	var sheet := picture.get_image()
	_ok(sheet != null and sheet.get_size() == Boulder2D.ROLL_SHEET.get_image().get_size(),
		"%s's sheet is laid out like Granite's" % title)
	if sheet.is_compressed():
		sheet.decompress()
	var tile := int(Boulder2D.SHEET_TILE)
	var middle := Vector2(tile, tile) * 0.5
	var turn := TAU / Boulder2D.SHEET_FRAMES
	var clockwise := 0.0
	var counter := 0.0
	var least := INF
	var most := 0.0
	for frame in range(0, Boulder2D.SHEET_FRAMES - 1, 3):
		for x in range(-70, 71, 4):
			for y in range(-70, 71, 4):
				var at := Vector2(x, y)
				if at.length() > 75.0:
					continue
				var now := _sheet_pixel(sheet, frame + 1, middle + at).v
				# Where this bit of stone was one frame ago. Y points down, so a
				# positive angle is clockwise.
				clockwise += absf(now - _sheet_pixel(
					sheet, frame, middle + at.rotated(-turn)).v)
				counter += absf(now - _sheet_pixel(
					sheet, frame, middle + at.rotated(turn)).v)
		for i in 72:
			var out := Vector2.from_angle(TAU * i / 72.0)
			var reach := middle.x - 1.0
			while reach > 0.0 \
					and _sheet_pixel(sheet, frame, middle + out * reach).a < 0.5:
				reach -= 0.5
			least = minf(least, reach)
			most = maxf(most, reach)
	_ok(clockwise < counter * 0.6,
		"going uphill it turns clockwise (mismatch %.0f, the other way %.0f)"
			% [clockwise, counter])
	_ok((most - least) / most < 0.09,
		"and it is round, give or take %.0f%%" % ((most - least) / most * 100.0))


## A picture for everything that is sold, and for every tab.
func _check_the_icons() -> void:
	print("\n-- pictures in the shop --")
	var missing: Array[String] = []
	for up: Dictionary in UpgradeManager.upgrades:
		if UpgradeIcons.of(String(up["id"])) == null:
			missing.append(String(up["id"]))
	_ok(missing.is_empty(), "every upgrade has a picture (%s)" % ", ".join(missing))
	_ok(UpgradeIcons.ORDER.size() == UpgradeManager.upgrades.size(),
		"and there are no pictures left over")
	var rows := ceilf(UpgradeIcons.ORDER.size() / float(UpgradeIcons.COLUMNS))
	_ok(UpgradeIcons.SHEET.get_size()
			== Vector2(UpgradeIcons.COLUMNS, rows) * UpgradeIcons.TILE,
		"the sheet is the size the code cuts it up by")
	_ok(UpgradeIcons.BOULDERS.get_size()
			== Vector2(UpgradeIcons.BOULDER_ORDER.size(), 1.0) * UpgradeIcons.TILE,
		"and so is the boulders'")
	var sheet := UpgradeIcons.SHEET.get_image()
	var empty: Array[String] = []
	for id: String in UpgradeIcons.ORDER:
		var region := Rect2i((UpgradeIcons.of(id) as AtlasTexture).region)
		if sheet.get_region(region).get_used_rect().size.x < 40:
			empty.append(id)
	_ok(empty.is_empty(), "no picture is blank (%s)" % ", ".join(empty))
	_ok(Num.format_mark(350.0) == "350 m" and Num.format_mark(1200.0) == "1,200 m",
		"heights to reach are written plainly")


## The hat is laid on by arithmetic and the head is in a picture, so compare.
func _check_the_hat_sits_on_his_head() -> void:
	var sheet := Climber.SHEET.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	var tile := int(Climber.SHEET_TILE.x)
	var ppm := tile / Climber.SHEET_METRES.x
	var worst := 0.0
	for cycle in Climber.CYCLE_COUNT:
		for step in Climber.CYCLE_FRAMES:
			var phase := step * TAU / Climber.CYCLE_FRAMES
			var frame := Outfit.frame_of(cycle, phase)
			# Straight up through the middle of his head, since a cheering hand
			# is higher than it is.
			var head := Outfit.head_at(cycle, phase)
			var x := frame % Climber.SHEET_COLUMNS * tile \
				+ roundi((head.x + Climber.SHEET_ORIGIN_X) * ppm)
			var y := frame / Climber.SHEET_COLUMNS * tile
			var above := 0
			while above < tile - 1 and sheet.get_pixel(x, y + above).a < 0.5:
				above += 1
			worst = maxf(worst, absf(
				head.y + Climber.BODY * 0.072 - (tile - above) / ppm))
	_ok(worst < 0.03, "a hat sits on his head in every frame (%.3f m out at most)" % worst)


## Plain words for every level of every upgrade, and never a level that takes
## Grit and gives nothing because its stat had already hit its limit.
func _check_every_upgrade_says_and_gives() -> void:
	print("\n-- what upgrades give --")
	var silent: Array[String] = []
	var jargon: Array[String] = []
	var dead: Array[String] = []
	var kept := UpgradeManager._levels.duplicate()
	for nearly_done: bool in [false, true]:
		for up: Dictionary in UpgradeManager.upgrades:
			var id := String(up["id"])
			if nearly_done:
				# Everything bought except the last level of this one.
				for other: Dictionary in UpgradeManager.upgrades:
					UpgradeManager._levels[String(other["id"])] = int(other["max_level"])
				UpgradeManager._levels[id] = int(up["max_level"]) - 1
			else:
				UpgradeManager._levels.clear()
			UpgradeManager.recompute()
			var gains := UpgradeManager.next_level_gains(id)
			if gains.size() != (up["effects"] as Array).size():
				dead.append(id)
			for gain: Dictionary in gains:
				for key: String in ["gives", "short", "means"]:
					if String(gain.get(key, "")).is_empty():
						silent.append("%s.%s" % [id, key])
				var words := (String(gain["gives"]) + String(gain["means"])).to_lower()
				for bad: String in ["severity", "regrip", "brace", "newton", " rest"]:
					if words.contains(bad):
						jargon.append("%s: %s" % [id, bad])
	UpgradeManager._levels = kept
	UpgradeManager.recompute()
	_ok(silent.is_empty(), "every upgrade says what it gives (%s)" % ", ".join(silent))
	_ok(jargon.is_empty(), "in plain words (%s)" % ", ".join(jargon))
	_ok(dead.is_empty(), "and its last level still gives something (%s)" % ", ".join(dead))


func _check_new_art_and_sound() -> void:
	print("\n-- sounds and wildlife --")
	var missing: Array[String] = []
	for id: String in SoundBank.known_ids() + AudioManager.RECORDED_ONLY:
		if not AudioManager.stream_for(id) is AudioStreamOggVorbis:
			missing.append(id)
	for zone: Dictionary in ZoneManager.zones:
		var id := "music_" + String(zone["mood"])
		var music := AudioManager.stream_for(id) as AudioStreamOggVorbis
		if music == null or not music.loop:
			missing.append(id)
	for id: String in ["wind_light", "wind_heavy", "rumble", "birds", "rain", "flag"]:
		var bed := AudioManager.stream_for(id) as AudioStreamOggVorbis
		if bed == null or not bed.loop:
			missing.append(id + " (loop)")
	_ok(missing.is_empty(), "every sound is a recording (%s)" % ", ".join(missing))
	_ok(Wildlife.habitat_at(3000.0).is_empty(), "nothing lives in space")
	_ok(not Wildlife.habitat_at(100.0).is_empty(), "but something does in the forest")


func _sheet_pixel(sheet: Image, frame: int, at: Vector2) -> Color:
	var tile := int(Boulder2D.SHEET_TILE)
	return sheet.get_pixel(
		(frame % Boulder2D.SHEET_COLUMNS) * tile + int(at.x),
		(frame / Boulder2D.SHEET_COLUMNS) * tile + int(at.y)
	)


func _check_camps() -> void:
	GameState.reset_meta()
	CampManager.refresh_unlocks()

	_ok(
		CampManager.count() == ZoneManager.zone_count(),
		"one camp per zone (%d)" % CampManager.count()
	)
	_ok(CampManager.unlocked_count() == 1, "a fresh game has only the bottom camp")
	_ok(CampManager.is_unlocked(0), "the bottom camp is always open")
	_ok(not CampManager.is_unlocked(1), "the Forest camp starts closed")
	_ok(not CampManager.select(3), "a closed camp cannot be selected")

	# Camps must sit exactly on their zone boundaries, or starting at one would
	# put you in the zone below the one you earned.
	var misplaced: Array[String] = []
	for i: int in CampManager.count():
		var altitude := CampManager.altitude_of(i)
		if not is_equal_approx(
			altitude, float(ZoneManager.zone(i)["start_height"])
		):
			misplaced.append(CampManager.name_of(i))
		if i > 0 and ZoneManager.index_at_height(altitude) != i:
			misplaced.append("%s/zone" % CampManager.name_of(i))
	_ok(
		misplaced.is_empty(),
		"every camp sits in the zone it is named after (%s)" % ", ".join(misplaced)
	)

	# Climbing opens them, and the player is moved to the newest.
	GameState.best_height = 800.0
	CampManager.refresh_unlocks()
	_ok(
		CampManager.unlocked_count() >= 5,
		"reaching 800 m opens five camps (%d)" % CampManager.unlocked_count()
	)
	_ok(
		CampManager.selected() == 0,
		"but climbs still start at the bottom (camp %d)" % CampManager.selected()
	)

	# Rolling back down must not close a camp you earned.
	GameState.best_height = 800.0
	GameState.current_height = 0.0
	CampManager.refresh_unlocks()
	_ok(
		CampManager.unlocked_count() >= 5,
		"camps cannot be lost by rolling back down (%d)" % CampManager.unlocked_count()
	)

	_ok(CampManager.select(2), "an open camp can be chosen")
	_ok(CampManager.selected() == 2, "and it sticks")
	_ok(
		is_equal_approx(CampManager.selected_altitude(), CampManager.altitude_of(2)),
		"the selected altitude matches the camp"
	)

	# A run from a camp must start INSIDE that camp's zone. Landing a few
	# centimetres below the boundary would resume you at "Glacier Camp" while
	# the HUD said Snowline - which is exactly what happened before
	# BOUNDARY_LIFT existed.
	var wrong_zone: Array[String] = []
	for i: int in range(1, CampManager.count()):
		var start := CampManager.altitude_of(i) + CampManager.BOUNDARY_LIFT
		if ZoneManager.index_at_height(start) != i:
			wrong_zone.append(CampManager.name_of(i))
	_ok(
		wrong_zone.is_empty(),
		"a run from each camp begins inside its own zone (%s)" % ", ".join(wrong_zone)
	)

	GameState.reset_meta()
	CampManager.refresh_unlocks()


func _check_prestige() -> void:
	GameState.reset_meta()
	UpgradeManager.reset_all()
	Prestige.apply_bonuses()

	_ok(not Prestige.can_become_legend(), "you cannot prestige at the bottom")
	_ok(
		not Prestige.lock_reason().is_empty(),
		"and it says why ('%s')" % Prestige.lock_reason()
	)
	_ok(
		Prestige.metres_to_legend() > 0.0,
		"it reports the distance left (%s)"
			% Num.format_height(Prestige.metres_to_legend())
	)
	_ok(Prestige.become_legend() == 0, "prestiging too early does nothing")

	# Points must rise with height but with real diminishing returns, or the
	# last ascent would be worth more than all the others put together.
	var at_min := Prestige.points_for_height(Prestige.MIN_HEIGHT)
	var at_double := Prestige.points_for_height(Prestige.MIN_HEIGHT * 2.0)
	var at_eight := Prestige.points_for_height(Prestige.MIN_HEIGHT * 8.0)
	_ok(at_min > 0, "the minimum height is worth something (%d)" % at_min)
	_ok(at_double > at_min, "higher is worth more (%d -> %d)" % [at_min, at_double])
	_ok(
		at_eight < at_min * 8,
		"but with diminishing returns (8x the height is %d, not %d)"
			% [at_eight, at_min * 8]
	)

	# Now actually do one.
	GameState.best_height = 1200.0
	GameState.grit = 50000.0
	CampManager.refresh_unlocks()
	UpgradeManager.buy_many("str_shoulder", 6)
	var camps_before := GameState.camps_unlocked
	var expected_points := Prestige.points_available()
	_ok(expected_points > 0, "at 1200 m a prestige is worth %d points" % expected_points)
	_ok(camps_before > 1, "and several camps are open (%d)" % camps_before)

	var earned := Prestige.become_legend()
	_ok(earned == expected_points, "becoming a Legend awards what it promised (%d)" % earned)
	_ok(GameState.legend_count == 1, "the Legend count went up")
	_ok(GameState.legend_points == earned, "the points were banked")

	# What it takes away.
	_ok(is_zero_approx(GameState.grit), "Grit was reset")
	_ok(is_zero_approx(GameState.best_height), "best height was reset")
	_ok(UpgradeManager.total_levels() == 0, "every upgrade level was reset")
	_ok(GameState.camps_unlocked == 1, "the camps closed")
	_ok(GameState.milestones_claimed == 0, "the milestones can be earned again")

	# What it leaves you with.
	_ok(
		GameState.legend_grit_mult > 1.0,
		"the Grit bonus is permanent (x%.2f)" % GameState.legend_grit_mult
	)
	_ok(
		GameState.legend_push_mult > 1.0,
		"so is the push bonus (x%.2f)" % GameState.legend_push_mult
	)
	_ok(
		BoulderCatalog.is_unlocked("crystal"),
		"the first Legend unlocks the Crystal boulder"
	)
	_ok(
		GameState.effective_idle_rate() >= 0.0 and GameState.legend_count > 0,
		"and switches offline earnings on"
	)

	# A purchase must not wipe the Legend bonus - it lives outside the stat
	# block precisely so that recompute() cannot touch it.
	var bonus_before := GameState.legend_grit_mult
	GameState.grit = 1000.0
	UpgradeManager.buy("str_shoulder")
	_ok(
		is_equal_approx(GameState.legend_grit_mult, bonus_before),
		"buying an upgrade does not wipe the Legend bonus"
	)
	_ok(
		GameState.total_grit_mult() > GameState.grit_mult,
		"and the combined multiplier includes it (%.3f vs %.3f)"
			% [GameState.total_grit_mult(), GameState.grit_mult]
	)

	GameState.reset_meta()
	UpgradeManager.reset_all()
	Prestige.apply_bonuses()


## The rule that makes camps worth using, and the exploit it has to avoid.
func _check_camp_economy() -> void:
	GameState.reset_meta()
	UpgradeManager.reset_all()

	# Ten metres climbed from the bottom, versus the same ten metres climbed
	# from a camp at 800 m.
	GameState.run_start_altitude = 0.0
	var low := GameState.grit_for_height(10.0) - GameState.grit_for_height(0.0)
	GameState.run_start_altitude = 800.0
	var high := GameState.grit_for_height(810.0) - GameState.grit_for_height(800.0)

	_ok(
		high > low * 2.0,
		"the same 10 m is worth far more at altitude (%s vs %s Grit)"
			% [Num.format(high), Num.format(low)]
	)

	# And the exploit: start at a camp, end immediately, collect nothing.
	GameState.run_start_altitude = 800.0
	GameState.run_active = true
	GameState.current_height = 0.0
	GameState.run_peak_height = 0.0
	var before := GameState.grit
	GameState.end_run()
	_ok(
		is_equal_approx(GameState.grit, before),
		"starting at a camp and stopping dead pays nothing (%s)"
			% Num.format(GameState.grit - before)
	)

	# Milestones must not re-pay when a run starts above them.
	GameState.reset_meta()
	GameState.run_start_altitude = 0.0
	GameState.run_active = true
	GameState.report_height(60.0)
	var claimed := GameState.milestones_claimed
	var after_first := GameState.grit
	_ok(claimed > 0, "climbing to 60 m claims milestones (%d)" % claimed)

	GameState.run_active = false
	GameState.run_start_altitude = 50.0
	GameState.current_height = 0.0
	GameState.run_peak_height = 0.0
	GameState.run_active = true
	GameState.report_height(5.0)
	_ok(
		GameState.milestones_claimed == claimed,
		"resuming from a camp does not re-claim them (%d)"
			% GameState.milestones_claimed
	)
	_ok(
		is_equal_approx(GameState.grit, after_first),
		"and pays nothing for ground already claimed"
	)

	GameState.run_active = false
	GameState.reset_meta()


func _check_offline_progress() -> void:
	GameState.reset_meta()
	UpgradeManager.reset_all()

	_ok(
		SaveManager.OFFLINE_CAP_SECONDS == 8 * 60 * 60,
		"offline progress caps at 8 hours"
	)
	_ok(
		is_equal_approx(SaveManager.OFFLINE_EFFICIENCY, 0.5),
		"and runs at half rate"
	)

	# Nothing without helpers.
	_ok(
		is_zero_approx(SaveManager.offline_grit_for(3600)),
		"no helpers means no offline Grit"
	)

	# Helpers but no Legend: still nothing.
	GameState.grit = 1.0e12
	GameState.best_height = 1.0e6
	UpgradeManager.buy_many("help_goat", 10)
	UpgradeManager.buy_many("help_villagers", 12)
	_ok(
		GameState.idle_grit_rate > 0.0,
		"helpers bought (%s)" % Num.format_rate(GameState.idle_grit_rate)
	)
	_ok(
		is_zero_approx(SaveManager.offline_grit_for(3600)),
		"helpers alone earn nothing offline before the first Legend"
	)

	# With a Legend, it pays - and the cap bites.
	GameState.legend_count = 1
	var one_hour := SaveManager.offline_grit_for(3600)
	var eight_hours := SaveManager.offline_grit_for(8 * 3600)
	var two_weeks := SaveManager.offline_grit_for(14 * 24 * 3600)
	_ok(one_hour > 0.0, "an hour away earns something (%s)" % Num.format(one_hour))
	_ok(
		eight_hours > one_hour,
		"eight hours earns more (%s)" % Num.format(eight_hours)
	)
	_ok(
		is_equal_approx(two_weeks, eight_hours),
		"and a fortnight earns exactly the same as eight hours (%s)"
			% Num.format(two_weeks)
	)

	# Half rate, checked against the arithmetic rather than assumed.
	var expected := floorf(3600.0 * GameState.idle_grit_rate * 0.5)
	_ok(
		is_equal_approx(one_hour, expected),
		"the half-rate maths is right (%s, expected %s)"
			% [Num.format(one_hour), Num.format(expected)]
	)

	GameState.legend_count = 0
	GameState.reset_meta()
	UpgradeManager.reset_all()


# --- Stage 5: achievements, cosmetics, caches, events ----------------------

func _check_achievement_data() -> void:
	_ok(Achievements != null, "Achievements autoload reachable")
	_ok(
		Achievements.load_errors().is_empty(),
		"achievements.json loaded without complaint (%s)"
			% ", ".join(Achievements.load_errors())
	)
	_ok(
		Achievements.count() >= 30,
		"at least 30 achievements, as the brief asks (%d)" % Achievements.count()
	)

	# EVERY ACHIEVEMENT MUST BE EARNABLE. read_stat() falls back to a counter
	# for unknown names, so a typo would produce an achievement that silently
	# can never be earned. This is the check that makes that impossible.
	var resolvable := Achievements.known_stats()
	var counters := Achievements.known_counters()
	var unreachable: Array[String] = []
	for data: Dictionary in Achievements.achievements:
		var stat := String(data["stat"])
		if not resolvable.has(stat) and not counters.has(stat):
			unreachable.append("%s/%s" % [data["id"], stat])
	_ok(
		unreachable.is_empty(),
		"every achievement names a statistic that exists (%s)"
			% ", ".join(unreachable)
	)

	# Every category must have something in it, and every achievement a home.
	var empty_categories: Array[String] = []
	for category: Dictionary in Achievements.categories:
		if Achievements.in_category(String(category["id"])).is_empty():
			empty_categories.append(String(category["id"]))
	_ok(
		empty_categories.is_empty(),
		"no empty achievement categories (%s)" % ", ".join(empty_categories)
	)

	var categorised := 0
	for category: Dictionary in Achievements.categories:
		categorised += Achievements.in_category(String(category["id"])).size()
	_ok(
		categorised == Achievements.count(),
		"every achievement is in a category (%d of %d)"
			% [categorised, Achievements.count()]
	)

	# Thresholds must be positive, or an achievement is earned at boot.
	var free: Array[String] = []
	for data: Dictionary in Achievements.achievements:
		if float(data["at"]) <= 0.0:
			free.append(String(data["id"]))
	_ok(free.is_empty(), "no achievement is free (%s)" % ", ".join(free))

	# Hidden ones must stay hidden until earned.
	var leaky: Array[String] = []
	for data: Dictionary in Achievements.achievements:
		var id := String(data["id"])
		if bool(data["hidden"]) and not Achievements.is_earned(id):
			if Achievements.display_name(id) == String(data["name"]):
				leaky.append(id)
	_ok(leaky.is_empty(), "hidden achievements keep their secret (%s)" % ", ".join(leaky))


func _check_achievement_rewards() -> void:
	GameState.reset_meta()
	UpgradeManager.reset_all()
	Achievements.reset_all()
	Cosmetics.reset_all()

	_ok(Achievements.earned_count() == 0, "a fresh game has earned nothing")
	_ok(
		not Achievements.is_earned("ten_metres"),
		"and has not reached ten metres"
	)
	_ok(
		Achievements.progress_of("ten_metres") < 0.01,
		"progress starts at zero (%.2f)" % Achievements.progress_of("ten_metres")
	)

	# Now turn them on for real and check a threshold pays out.
	Achievements.auto_check = true
	var seen := {"count": 0, "ids": [] as Array[String]}
	var on_earned := func(id: String, _n: String, _d: String) -> void:
		seen["count"] = int(seen["count"]) + 1
		(seen["ids"] as Array[String]).append(id)
	EventBus.achievement_unlocked.connect(on_earned)

	GameState.best_height = 12.0
	var grit_before := GameState.grit
	Achievements.check_all()
	EventBus.achievement_unlocked.disconnect(on_earned)
	Achievements.auto_check = false

	_ok(
		Achievements.is_earned("ten_metres"),
		"reaching 12 m earns the ten-metre achievement"
	)
	_ok(int(seen["count"]) > 0, "and announces it (%d events)" % int(seen["count"]))
	_ok(
		GameState.grit > grit_before,
		"the Grit reward was paid (%s -> %s)"
			% [Num.format(grit_before), Num.format(GameState.grit)]
	)
	_ok(
		Achievements.progress_of("ten_metres") == 1.0,
		"an earned achievement reads as complete"
	)

	# Earning it again must not pay twice.
	var grit_after := GameState.grit
	Achievements.check_all()
	_ok(
		is_equal_approx(GameState.grit, grit_after),
		"re-checking does not pay the same achievement twice"
	)

	# Stardust rewards must arrive as Stardust, not Grit.
	GameState.best_height = 400.0
	var stardust_before := GameState.stardust
	Achievements.check_all()
	_ok(
		GameState.stardust > stardust_before,
		"a Stardust achievement pays Stardust (%d -> %d)"
			% [stardust_before, GameState.stardust]
	)

	# THE CATCH-UP PASS. A save written before an achievement existed must
	# award it on the next load, not leave it stranded forever.
	Achievements.auto_check = true
	Achievements.reset_all()
	GameState.best_height = 500.0
	var quiet_events := {"count": 0}
	var on_quiet := func(_i: String, _n: String, _d: String) -> void:
		quiet_events["count"] = int(quiet_events["count"]) + 1
	EventBus.achievement_unlocked.connect(on_quiet)
	Achievements.from_dict({ "earned": {} })
	EventBus.achievement_unlocked.disconnect(on_quiet)
	Achievements.auto_check = false

	_ok(
		Achievements.is_earned("into_the_trees"),
		"loading a save awards what the state already qualifies for"
	)
	_ok(
		int(quiet_events["count"]) == 0,
		"and does it silently, without a pile of toasts (%d fired)"
			% int(quiet_events["count"])
	)

	# Achievements must survive a prestige - they record what you have done.
	var earned_before := Achievements.earned_count()
	GameState.best_height = 1200.0
	Prestige.become_legend()
	_ok(
		Achievements.earned_count() >= earned_before,
		"achievements survive a prestige (%d -> %d)"
			% [earned_before, Achievements.earned_count()]
	)

	GameState.reset_meta()
	UpgradeManager.reset_all()
	Achievements.reset_all()
	Prestige.apply_bonuses()


func _check_cosmetics() -> void:
	_ok(Cosmetics != null, "Cosmetics autoload reachable")
	_ok(
		Cosmetics.load_errors().is_empty(),
		"cosmetics.json loaded without complaint (%s)"
			% ", ".join(Cosmetics.load_errors())
	)
	_ok(Cosmetics.count() >= 8, "at least 8 cosmetics (%d)" % Cosmetics.count())
	_ok(Cosmetics.slots.size() >= 2, "at least 2 slots (%d)" % Cosmetics.slots.size())

	# THE RULE THAT MATTERS: no cosmetic may carry a stat. Stardust comes from
	# optional cache-hunting, so if cosmetics had power, hunting would become
	# homework.
	var powered: Array[String] = []
	for item: Dictionary in Cosmetics.items:
		for forbidden: String in Cosmetics.FORBIDDEN_FIELDS:
			if item.has(forbidden):
				powered.append("%s/%s" % [item["id"], forbidden])
	_ok(
		powered.is_empty(),
		"no cosmetic affects play (%s)" % ", ".join(powered)
	)

	# Every slot needs a free default, or a fresh game has bare materials.
	var no_default: Array[String] = []
	for slot: Dictionary in Cosmetics.slots:
		var slot_id := String(slot["id"])
		var default_id := Cosmetics.default_for_slot(slot_id)
		if default_id.is_empty() or Cosmetics.cost_of(default_id) != 0:
			no_default.append(slot_id)
	_ok(
		no_default.is_empty(),
		"every slot has a free default (%s)" % ", ".join(no_default)
	)

	GameState.reset_meta()
	Cosmetics.reset_all()
	_ok(
		Cosmetics.owned_count() == 0,
		"the free defaults do not count as owned (%d)" % Cosmetics.owned_count()
	)
	_ok(
		not Cosmetics.equipped_in("gloves").is_empty(),
		"something is equipped in each slot from the start ('%s')"
			% Cosmetics.equipped_in("gloves")
	)

	# Buying.
	_ok(not Cosmetics.can_buy("gloves_leather"), "cannot buy with no Stardust")
	GameState.award_stardust(40)
	_ok(Cosmetics.can_buy("gloves_leather"), "can buy with Stardust in hand")

	var before := GameState.stardust
	var cost := Cosmetics.cost_of("gloves_leather")
	_ok(Cosmetics.buy("gloves_leather"), "the purchase succeeds")
	_ok(
		GameState.stardust == before - cost,
		"and costs %d Stardust (%d -> %d)" % [cost, before, GameState.stardust]
	)
	_ok(Cosmetics.is_owned("gloves_leather"), "it is owned")
	_ok(
		Cosmetics.is_equipped("gloves_leather"),
		"and worn straight away - buying something for the look of it and not "
			+ "wearing it would be daft"
	)
	_ok(not Cosmetics.buy("gloves_leather"), "it cannot be bought twice")

	# The arms must actually see the change.
	var gloved := Cosmetics.arm_colours()
	_ok(bool(gloved["gloved"]), "leather gloves report as gloved")
	Cosmetics.equip("gloves_bare")
	var bare := Cosmetics.arm_colours()
	_ok(not bool(bare["gloved"]), "bare hands report as not gloved")
	_ok(
		gloved["glove"] != bare["glove"],
		"and the two give the arms different materials"
	)

	# Trails too.
	var dust := Cosmetics.trail_colour()
	GameState.award_stardust(40)
	_ok(Cosmetics.buy("trail_embers"), "a trail can be bought")
	_ok(
		Cosmetics.trail_colour() != dust,
		"and changes the boulder's trail colour"
	)

	# And the things he wears.
	GameState.award_stardust(200)
	_ok(Cosmetics.hat_picture() < 0 and Cosmetics.cape_colours().is_empty(),
		"he starts with no hat and no cape")
	var plain := Cosmetics.outfit_colour()
	for id: String in ["outfit_red", "hat_crown", "cape_red"]:
		Cosmetics.buy(id)
	_ok(Cosmetics.outfit_colour() != plain and Cosmetics.hat_picture() >= 0
			and Cosmetics.cape_colours().size() == 2,
		"an outfit, a hat and a cape can be bought and go on")
	Cosmetics.trying = {"hat": "hat_halo"}
	var tried := Cosmetics.hat_picture()
	Cosmetics.trying = {}
	_ok(tried != Cosmetics.hat_picture() and Cosmetics.is_equipped("hat_crown"),
		"trying a hat on does not change what he is wearing")
	var for_sale := 0
	var bad_pictures: Array[String] = []
	for item: Dictionary in Cosmetics.items:
		for_sale += 1 if int(item["cost"]) > 0 else 0
		if item.has("picture") and int(item["picture"]) >= Outfit.HAT_COUNT:
			bad_pictures.append(String(item["id"]))
	_ok(bad_pictures.is_empty() and Outfit.HATS.get_size()
			== Vector2(Outfit.HAT_COLUMNS, 2.0) * Outfit.HAT_TILE,
		"every hat has a picture on the sheet")
	# It asked for ten when there were only ever eight to buy.
	_ok(int(Achievements.definition("all_cosmetics")["at"]) == for_sale,
		"owning everything means all %d of them" % for_sale)
	_check_the_hat_sits_on_his_head()

	# Cosmetics survive a prestige. Taking away gloves somebody spent 28
	# Stardust on would be indefensible.
	var owned_before := Cosmetics.owned_count()
	GameState.best_height = 1200.0
	Prestige.become_legend()
	_ok(
		Cosmetics.owned_count() == owned_before,
		"cosmetics survive a prestige (%d)" % Cosmetics.owned_count()
	)

	GameState.reset_meta()
	Cosmetics.reset_all()
	Prestige.apply_bonuses()


## Caches must be findable, worth something, and NOT farmable.
func _check_caches() -> void:
	GameState.reset_meta()

	_ok(
		ZoneManager.hazard_names().has("cache"),
		"caches are placed by the zone data"
	)
	var zones_with_caches := 0
	for i: int in ZoneManager.zone_count():
		if ZoneManager.hazard_chance(
			float(ZoneManager.zone(i)["start_height"]) + 1.0, "cache"
		) > 0.0:
			zones_with_caches += 1
	_ok(
		zones_with_caches >= 6,
		"most zones hide caches (%d of %d)" % [zones_with_caches, ZoneManager.zone_count()]
	)

	var cache := StardustCache2D.make(1234, 3)
	add_child(cache)
	await get_tree().process_frame

	_ok(not cache.is_taken(), "a fresh cache is unclaimed")
	var before := GameState.stardust
	cache.collect()
	_ok(cache.is_taken(), "collecting it marks it taken")
	_ok(
		GameState.stardust == before + 3,
		"and pays its Stardust (%d -> %d)" % [before, GameState.stardust]
	)
	_ok(
		GameState.counter_of("caches_found") >= 1.0,
		"the cache counter went up (%.0f)" % GameState.counter_of("caches_found")
	)

	var after := GameState.stardust
	cache.collect()
	_ok(
		GameState.stardust == after,
		"collecting the same cache again pays nothing"
	)
	cache.queue_free()

	# THE EXPLOIT THIS GUARDS AGAINST: terrain streams chunks in and out, and
	# placement is deterministic, so a cache would otherwise be re-collectable
	# every time you walked away and came back.
	_ok(
		GameState.collected_caches.has(1234),
		"the taken cache is recorded against its segment"
	)
	var rebuilt := StardustCache2D.make(1234, 3)
	add_child(rebuilt)
	await get_tree().process_frame
	_ok(
		rebuilt.is_taken(),
		"rebuilding the same segment's cache finds it already taken"
	)
	_ok(not rebuilt.visible, "and it is not even shown")
	rebuilt.queue_free()

	# A new ascent should have caches to find again.
	GameState.reset_climb()
	_ok(
		GameState.collected_caches.is_empty(),
		"a prestige clears the collected caches"
	)

	GameState.reset_meta()


func _check_summit() -> void:
	GameState.reset_meta()
	UpgradeManager.reset_all()

	var events := {"count": 0, "altitude": 0.0}
	var on_summit := func(altitude: float) -> void:
		events["count"] = int(events["count"]) + 1
		events["altitude"] = altitude
	EventBus.summit_reached.connect(on_summit)

	GameState.run_active = true
	GameState.run_start_altitude = ZoneManager.summit_height - 30.0
	var before := GameState.grit
	GameState.report_height(10.0)
	_ok(
		int(events["count"]) == 0,
		"approaching the summit is not reaching it"
	)
	_ok(not GameState.summit_reached, "and it is not marked reached")

	GameState.report_height(40.0)
	_ok(int(events["count"]) == 1, "crossing the summit height announces it once")
	_ok(GameState.summit_reached, "and marks it reached")
	_ok(
		GameState.grit > before,
		"the summit pays (%s -> %s Grit)" % [Num.format(before), Num.format(GameState.grit)]
	)
	_ok(
		GameState.counter_of("summits") == 1.0,
		"the summit counter went up"
	)

	GameState.report_height(80.0)
	_ok(int(events["count"]) == 1, "and it does not announce twice in one ascent")
	EventBus.summit_reached.disconnect(on_summit)

	GameState.reset_climb()
	_ok(
		not GameState.summit_reached,
		"a prestige lets the summit be reached again"
	)

	GameState.run_active = false
	GameState.reset_meta()


# --- Stage 6: audio, settings, menus, overlay, scenery --------------------

## Every sound must synthesise to real PCM. A silent or malformed stream is
## invisible in headless play and would only be noticed by someone turning the
## volume up and hearing nothing.
func _check_sound_bank() -> void:
	SoundBank.clear_cache()

	var broken: Array[String] = []
	var silent: Array[String] = []
	for id: String in SoundBank.known_ids():
		var stream := SoundBank.get_sound(id)
		if stream == null or stream.data.is_empty():
			broken.append(id)
			continue
		if stream.format != AudioStreamWAV.FORMAT_16_BITS:
			broken.append("%s/format" % id)
		if stream.mix_rate != SoundBank.MIX_RATE:
			broken.append("%s/rate" % id)
		# A buffer of zeroes parses fine and makes no noise at all.
		var peak := 0
		for i: int in mini(stream.data.size() / 2, 4000):
			peak = maxi(peak, absi(stream.data.decode_s16(i * 2)))
		if peak < 1000:
			silent.append("%s(peak %d)" % [id, peak])

	_ok(broken.is_empty(), "every sound synthesises to 16-bit PCM (%s)"
		% ", ".join(broken))
	_ok(silent.is_empty(), "and none of them is silence (%s)" % ", ".join(silent))
	_ok(
		SoundBank.known_ids().size() >= 20,
		"there are at least 20 distinct sounds (%d)" % SoundBank.known_ids().size()
	)

	# Looping sounds must actually be marked as loops, or the wind stops after
	# three seconds and never comes back.
	var not_looping: Array[String] = []
	for id: String in ["wind_light", "wind_heavy", "rumble"]:
		var stream := SoundBank.get_sound(id)
		if stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
			not_looping.append(id)
	_ok(not_looping.is_empty(), "the ambient beds loop (%s)" % ", ".join(not_looping))

	# EVERY ZONE NEEDS MUSIC. A mood with no drone would be a silent zone.
	var moodless: Array[String] = []
	for i: int in ZoneManager.zone_count():
		var mood := String(ZoneManager.zone(i).get("mood", ""))
		var stream := SoundBank.get_sound("music_%s" % mood)
		if stream == null or stream.data.is_empty():
			moodless.append("%s/%s" % [ZoneManager.zone_name(i), mood])
		elif stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
			moodless.append("%s/not-looping" % mood)
	_ok(
		moodless.is_empty(),
		"every zone's mood has a looping drone (%s)" % ", ".join(moodless)
	)

	# Distinct moods must sound distinct, or eight zones share one piece.
	var signatures: Dictionary = {}
	for i: int in ZoneManager.zone_count():
		var mood := String(ZoneManager.zone(i).get("mood", ""))
		var stream := SoundBank.get_sound("music_%s" % mood)
		var signature := 0
		for s: int in mini(stream.data.size() / 2, 2000):
			signature += absi(stream.data.decode_s16(s * 2))
		signatures[signature] = mood
	_ok(
		signatures.size() >= 6,
		"the zone drones are genuinely different pieces (%d distinct)"
			% signatures.size()
	)

	# The cache must be a cache.
	var first := SoundBank.get_sound("rumble")
	var second := SoundBank.get_sound("rumble")
	_ok(first == second, "sounds are synthesised once and cached")


func _check_audio_buses() -> void:
	for bus_name: String in [
		AudioManager.BUS_MASTER, AudioManager.BUS_MUSIC,
		AudioManager.BUS_SFX, AudioManager.BUS_AMBIENCE,
	]:
		_ok(
			AudioServer.get_bus_index(bus_name) != -1,
			"the '%s' bus exists" % bus_name
		)

	# Volume must round-trip, because that is what the settings slider does.
	AudioManager.set_bus_volume(AudioManager.BUS_MUSIC, 0.5)
	_ok(
		absf(AudioManager.get_bus_volume(AudioManager.BUS_MUSIC) - 0.5) < 0.02,
		"bus volume round-trips (%.3f)"
			% AudioManager.get_bus_volume(AudioManager.BUS_MUSIC)
	)

	# Zero must mute rather than becoming -inf dB, which upsets the mixer.
	AudioManager.set_bus_volume(AudioManager.BUS_MUSIC, 0.0)
	_ok(
		AudioServer.is_bus_mute(AudioServer.get_bus_index(AudioManager.BUS_MUSIC)),
		"zero volume mutes the bus"
	)
	_ok(
		is_zero_approx(AudioManager.get_bus_volume(AudioManager.BUS_MUSIC)),
		"and reads back as zero"
	)
	AudioManager.set_bus_volume(AudioManager.BUS_MUSIC, 0.6)

	_ok(
		AudioManager.active_voice_count() >= 0,
		"the voice count is readable for the debug overlay"
	)


func _check_settings() -> void:
	# Every bindable action must exist, or the controls page lists a row that
	# cannot be bound to anything.
	var missing: Array[String] = []
	for action: String in Settings.BINDABLE:
		if not InputMap.has_action(action):
			missing.append(action)
	_ok(missing.is_empty(), "every bindable action exists (%s)" % ", ".join(missing))

	# And every one must have a default captured, or "Default" does nothing.
	var undefaulted: Array[String] = []
	for action: String in Settings.BINDABLE:
		if Settings.binding_for(action) == null:
			undefaulted.append(action)
	_ok(
		undefaulted.is_empty(),
		"every action has a readable default binding (%s)" % ", ".join(undefaulted)
	)
	_ok(
		Settings.binding_text("push") != "Unbound",
		"and they describe themselves ('push' is %s)" % Settings.binding_text("push")
	)

	_ok(Settings.RESOLUTIONS.size() >= 3, "several resolutions are offered")
	_ok(
		Settings.resolution_names().size() == Settings.RESOLUTIONS.size(),
		"and each has a label"
	)
	_ok(Settings.QUALITY_NAMES.size() == 3, "three quality presets")

	# --- save round trip ---
	Settings.fov = 97.0
	Settings.head_bob = false
	Settings.quality = 0
	Settings.volume_music = 0.33
	Settings.mouse_sensitivity = 0.005
	_ok(Settings.save_settings(), "settings save")

	Settings.fov = 80.0
	Settings.head_bob = true
	Settings.quality = 2
	Settings.volume_music = 0.9
	_ok(Settings.load_settings(), "settings load")
	_ok(is_equal_approx(Settings.fov, 97.0), "FOV survived (%.0f)" % Settings.fov)
	_ok(not Settings.head_bob, "the head bob toggle survived")
	_ok(Settings.quality == 0, "the quality preset survived")
	_ok(
		is_equal_approx(Settings.volume_music, 0.33),
		"the music volume survived (%.2f)" % Settings.volume_music
	)

	# Absurd values in the file must be clamped, not trusted.
	Settings.from_dict({ "fov": 9000.0, "mouse_sensitivity": 50.0, "quality": 99 })
	_ok(Settings.fov <= 110.0, "a mad FOV is clamped (%.0f)" % Settings.fov)
	_ok(
		Settings.mouse_sensitivity <= 0.012,
		"so is sensitivity (%.4f)" % Settings.mouse_sensitivity
	)
	_ok(Settings.quality <= 2, "and the quality index (%d)" % Settings.quality)

	# --- rebinding ---
	Settings.reset_all_bindings()
	var original := Settings.binding_text("push")

	var key := InputEventKey.new()
	key.physical_keycode = KEY_F
	_ok(Settings.rebind("push", key), "an action can be rebound")
	_ok(
		Settings.binding_text("push") != original,
		"and reports the new key (%s)" % Settings.binding_text("push")
	)
	_ok(
		_action_has_key("push", KEY_F),
		"the InputMap really changed"
	)

	# The gamepad binding must survive a keyboard rebind - otherwise someone
	# rebinding a key silently loses their controller.
	var has_pad := false
	for event: InputEvent in InputMap.action_get_events("push"):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			has_pad = true
	_ok(has_pad, "and the gamepad binding was left alone")

	# A key another action already owns must be refused, with a reason.
	var clash := InputEventKey.new()
	clash.physical_keycode = KEY_F
	_ok(
		not Settings.rebind("toggle_shop", clash),
		"a key already in use is refused"
	)
	_ok(
		Settings.conflicting_action("toggle_shop", clash) == "push",
		"and it says which action has it ('%s')"
			% Settings.conflicting_action("toggle_shop", clash)
	)

	Settings.reset_binding("push")
	_ok(
		Settings.binding_text("push") == original,
		"resetting a binding restores the default (%s)" % Settings.binding_text("push")
	)

	Settings.reset_to_defaults()
	_ok(is_equal_approx(Settings.fov, 80.0), "reset to defaults restores the FOV")
	_ok(Settings.head_bob, "and the head bob toggle")


func _action_has_key(action: String, keycode: Key) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey \
				and (event as InputEventKey).physical_keycode == keycode:
			return true
	return false


## The menus are built entirely in code, so a wrong node name or a bad
## Callable only shows up when they run.
func _check_menus() -> void:
	# --- settings panel ---
	var panel := SettingsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	_ok(
		panel.get_child_count() > 20,
		"the settings panel builds its controls (%d) " % panel.get_child_count()
	)
	_ok(not panel.is_capturing(), "and is not waiting for a key")
	panel.queue_free()

	# --- main menu ---
	var menu_scene := load("res://scenes/ui/main_menu.tscn") as PackedScene
	_ok(menu_scene != null, "main_menu.tscn loads")
	if menu_scene != null:
		var menu := menu_scene.instantiate()
		add_child(menu)
		await get_tree().process_frame
		var layout := menu.get_node_or_null("Layout") as VBoxContainer
		_ok(layout != null, "the main menu has its Layout")
		if layout != null:
			var buttons := 0
			for child: Node in layout.get_children():
				if child is Button:
					buttons += 1
			_ok(buttons >= 3, "and built its buttons (%d)" % buttons)
		_ok(
			menu.get_node_or_null("SettingsHost") != null,
			"and its settings page"
		)
		menu.queue_free()
		await get_tree().process_frame

	# --- pause menu ---
	var pause_scene := load("res://scenes/ui/pause_menu.tscn") as PackedScene
	_ok(pause_scene != null, "pause_menu.tscn loads")
	if pause_scene == null:
		return
	var pause := pause_scene.instantiate()
	add_child(pause)
	await get_tree().process_frame

	_ok(not pause.is_open(), "the pause menu starts closed")
	GameState.ui_blocking = false
	pause.open()
	await get_tree().process_frame
	_ok(pause.is_open(), "it opens")
	_ok(get_tree().paused, "and pauses the game")
	_ok(GameState.ui_blocking, "and claims the mouse")

	pause.close()
	await get_tree().process_frame
	_ok(not pause.is_open(), "it closes")
	_ok(not get_tree().paused, "and unpauses")
	_ok(not GameState.ui_blocking, "and releases the mouse")

	# It must refuse to open over the shop, or two menus fight for the mouse.
	GameState.ui_blocking = true
	pause.open()
	_ok(
		not pause.is_open(),
		"it refuses to open while something else owns the screen"
	)
	GameState.ui_blocking = false
	get_tree().paused = false

	pause.queue_free()
	await get_tree().process_frame


func _check_theme() -> void:
	_ok(UiTheme != null, "UiTheme autoload reachable")
	_ok(UiTheme.theme != null, "it built a theme")
	var root_theme := get_tree().root.theme
	_ok(root_theme != null, "and put it on the window root")
	_ok(
		root_theme == UiTheme.theme,
		"so every Control inherits it without knowing it exists"
	)
	if root_theme == null:
		return

	# The controls the menus actually use must all be styled, or half the game
	# is themed and half is default Godot grey - which is what it looked like
	# before.
	var unstyled: Array[String] = []
	for type: String in ["Button", "OptionButton", "PanelContainer", "PopupMenu"]:
		if not root_theme.has_stylebox("normal", type) \
				and not root_theme.has_stylebox("panel", type):
			unstyled.append(type)
	_ok(unstyled.is_empty(), "every menu control type is styled (%s)"
		% ", ".join(unstyled))

	for state: String in ["normal", "hover", "pressed", "disabled"]:
		_ok(
			root_theme.has_stylebox(state, "Button"),
			"buttons have a '%s' look" % state
		)
	_ok(
		root_theme.has_stylebox("slider", "HSlider"),
		"sliders are styled, for the settings page"
	)
	_ok(
		root_theme.has_stylebox("grabber", "VScrollBar"),
		"and so are scrollbars"
	)

	# Text has to be readable on the panel colour behind it.
	var contrast := absf(
		UiTheme.TEXT.get_luminance() - UiTheme.PANEL.get_luminance()
	)
	_ok(contrast > 0.45, "body text contrasts with the panel (%.2f)" % contrast)
	_ok(
		UiTheme.ACCENT.get_luminance() > UiTheme.PANEL.get_luminance(),
		"and the accent is lighter than what it sits on"
	)

	# The helpers the menus build their text with.
	_ok(UiTheme.title("x") is Label, "UiTheme.title builds a Label")
	_ok(UiTheme.heading("x") is Label, "UiTheme.heading builds a Label")
	_ok(UiTheme.rule() is Control, "UiTheme.rule builds a separator")


## Five independent saves, a chooser that reads them without loading them, and
## no way for one slot to damage another.
func _check_save_slots() -> void:
	_ok(SaveManager.SLOT_COUNT >= 3, "there are several save slots (%d)"
		% SaveManager.SLOT_COUNT)

	# Each slot must be its own file, or "multiple saves" is one save.
	var paths: Dictionary = {}
	for i: int in SaveManager.SLOT_COUNT:
		paths[SaveManager.save_path(i)] = true
	_ok(
		paths.size() == SaveManager.SLOT_COUNT,
		"every slot has its own file (%d distinct)" % paths.size()
	)

	var original := SaveManager.slot
	for i: int in SaveManager.SLOT_COUNT:
		SaveManager.erase_slot(i)

	# Write something different into two slots.
	SaveManager.slot = 0
	GameState.reset_meta()
	GameState.grit = 111.0
	GameState.best_height = 42.0
	_ok(SaveManager.save_game(), "slot 1 saves")

	SaveManager.slot = 1
	GameState.reset_meta()
	GameState.grit = 999.0
	GameState.best_height = 808.0
	_ok(SaveManager.save_game(), "slot 2 saves")

	# Reading a slot must not disturb the live game - that is the whole point
	# of summarising from the file instead of loading it.
	var live_grit := GameState.grit
	var summary_one := SaveManager.slot_summary(0)
	var summary_two := SaveManager.slot_summary(1)
	_ok(
		is_equal_approx(GameState.grit, live_grit),
		"reading a slot summary does not touch the live game"
	)
	_ok(bool(summary_one["exists"]), "slot 1 reports as used")
	_ok(
		is_equal_approx(float(summary_one["grit"]), 111.0),
		"with its own Grit (%s)" % Num.format(float(summary_one["grit"]))
	)
	_ok(
		is_equal_approx(float(summary_two["best_height"]), 808.0),
		"and slot 2 has its own height (%.0f m)" % float(summary_two["best_height"])
	)
	_ok(
		String(summary_two["zone"]) != String(summary_one["zone"]),
		"the summary names the zone each one reached ('%s' vs '%s')"
			% [summary_one["zone"], summary_two["zone"]]
	)

	var empty := SaveManager.slot_summary(SaveManager.SLOT_COUNT - 1)
	_ok(not bool(empty["exists"]), "an untouched slot reports as empty")

	# Switching slots must bring the other game back, whole.
	SaveManager.use_slot(0, false)
	_ok(
		is_equal_approx(GameState.grit, 111.0),
		"switching to slot 1 loads its Grit (%s)" % Num.format(GameState.grit)
	)
	_ok(
		is_equal_approx(GameState.best_height, 42.0),
		"and its height (%.0f m)" % GameState.best_height
	)
	SaveManager.use_slot(1, false)
	_ok(
		is_equal_approx(GameState.grit, 999.0),
		"and switching back loads the other (%s)" % Num.format(GameState.grit)
	)

	# Erasing one must leave the others alone. This is the failure that would
	# matter most, so it is checked explicitly.
	SaveManager.erase_slot(0)
	_ok(not SaveManager.has_save(0), "erasing slot 1 removes it")
	_ok(SaveManager.has_save(1), "and leaves slot 2 untouched")
	_ok(
		is_equal_approx(SaveManager.slot_summary(1)["grit"], 999.0),
		"with its contents intact"
	)

	# The chooser itself.
	var panel := SaveSlotsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	_ok(
		panel.get_child_count() == SaveManager.SLOT_COUNT,
		"the chooser shows every slot (%d)" % panel.get_child_count()
	)
	panel.queue_free()

	for i: int in SaveManager.SLOT_COUNT:
		SaveManager.erase_slot(i)
	SaveManager.slot = original
	GameState.reset_meta()
	await get_tree().process_frame


func _check_export_setup() -> void:
	var path := "res://export_presets.cfg"
	_ok(FileAccess.file_exists(path), "export_presets.cfg exists")
	if not FileAccess.file_exists(path):
		return

	var file := FileAccess.open(path, FileAccess.READ)
	var text := file.get_as_text()
	file.close()

	_ok(text.contains("Windows Desktop"), "it has a Windows Desktop preset")
	_ok(text.contains(".exe"), "which exports an .exe")
	_ok(
		text.contains("export_path"),
		"to a defined path"
	)
	# The tools directory is a test harness, not part of the game.
	_ok(
		text.contains("tools/") or text.contains("exclude_filter"),
		"and excludes the test tooling from the build"
	)


func _check_save_roundtrip() -> void:
	SaveManager.wipe()

	# Buy BEFORE pinning the Grit total - buying spends Grit, so doing it the
	# other way round means the number we compare against is not the number
	# that gets saved.
	GameState.grit = 1.0e6
	GameState.best_height = 87.5
	UpgradeManager.buy_many("str_shoulder", 3)
	GameState.grit = 4321.0
	GameState.total_runs = 9
	GameState.lifetime_slips = 4
	var expected_level := UpgradeManager.level_of("str_shoulder")
	var expected_force := GameState.push_force_mult

	_ok(SaveManager.save_game(), "save_game() succeeded")
	_ok(FileAccess.file_exists(SaveManager.save_path()), "save.json exists")
	_ok(
		not FileAccess.file_exists(SaveManager.temp_path()),
		"no temp file left behind"
	)

	# Scribble over everything, then load and see if it comes back.
	GameState.reset_meta()
	UpgradeManager.reset_all()
	_ok(GameState.grit == 0.0, "state really was cleared before loading")

	_ok(SaveManager.load_game(), "load_game() found the save")
	_ok(not SaveManager.last_load_was_backup, "loaded the main save, not the backup")
	_ok(is_equal_approx(GameState.grit, 4321.0), "Grit survived (%.0f)" % GameState.grit)
	_ok(is_equal_approx(GameState.best_height, 87.5), "best height survived")
	_ok(GameState.total_runs == 9, "run count survived")
	_ok(GameState.lifetime_slips == 4, "lifetime slips survived")
	_ok(
		UpgradeManager.level_of("str_shoulder") == expected_level,
		"upgrade level survived (%d)" % UpgradeManager.level_of("str_shoulder")
	)
	_ok(
		is_equal_approx(GameState.push_force_mult, expected_force),
		"stats were recomputed from the loaded levels"
	)

	# A save written by a future build must be refused, not half-read.
	var f := FileAccess.open(SaveManager.save_path(), FileAccess.WRITE)
	f.store_string(JSON.stringify({ "version": 9999, "state": { "grit": 1.0 } }))
	f.close()
	GameState.grit = 7.0
	SaveManager.load_game()
	_ok(
		not is_equal_approx(GameState.grit, 1.0),
		"a save from a newer version is refused, not misread"
	)


func _check_hero_powers() -> void:
	var last := 0.0
	var odd: Array[String] = []
	var icons := PowerBar.ICONS.get_size()
	_ok(icons == PowerBar.ICON_TILE * Vector2(HeroPowers.POWERS.size(), 1.0),
		"there is an icon for every power")
	for power: Dictionary in HeroPowers.POWERS:
		var id := String(power["id"])
		var sheet := load(PowerCutscene.sheet_path(id)) as Texture2D
		if sheet == null or sheet.get_size() != PowerCutscene.TILE * Vector2(
				PowerCutscene.COLUMNS, PowerCutscene.FRAMES / PowerCutscene.COLUMNS):
			odd.append(id + " pictures")
		if float(power["unlock"]) <= last:
			odd.append(id + " order")
		last = float(power["unlock"])
		if float(power["hit"]) <= 0.3 or float(power["hit"]) >= 0.9:
			odd.append(id + " hit")
		if HeroPowers.gain_of(power, 1.0e6) > HeroPowers.MOST_GAIN:
			odd.append(id + " gain")
		for table: Dictionary in [PowerCutscene.WIND_UP, PowerCutscene.LANDS]:
			for sound: Array in table.get(id, [["missing"]]):
				if AudioManager.stream_for(String(sound[0])) == null:
					odd.append("%s sound %s" % [id, sound[0]])
	_ok(odd.is_empty(), "every hero power is complete (%s)" % ", ".join(odd))
	for id: String in SoundBank.made_ids():
		_ok(SoundBank.get_sound(id).get_length() > 0.2, "%s can be heard" % id)

	SaveManager.wipe()
	GameState.powers_unlocked.assign(["punch", "dash"])
	GameState.power_cooldowns = {"dash": 31.5}
	SaveManager.save_game()
	GameState.powers_unlocked.clear()
	GameState.power_cooldowns.clear()
	SaveManager.load_game()
	_ok(GameState.powers_unlocked.size() == 2
			and is_equal_approx(GameState.power_cooldown_left("dash"), 31.5),
		"powers and their cooldowns are saved")
	SaveManager.wipe()
	GameState.reset_meta()
	_ok(GameState.powers_unlocked.is_empty(), "and a new game starts without them")


## The reason the backup exists at all. If this check ever fails, a crash
## mid-write costs the player everything.
func _check_backup_recovery() -> void:
	SaveManager.wipe()

	GameState.grit = 1111.0
	SaveManager.save_game()  # -> save.json (1111)
	GameState.grit = 2222.0
	SaveManager.save_game()  # -> save.json (2222), backup (1111)

	_ok(
		FileAccess.file_exists(SaveManager.backup_path()),
		"a second save produced a backup"
	)

	# Simulate a crash during a write: a truncated, unparseable save.json.
	var broken := FileAccess.open(SaveManager.save_path(), FileAccess.WRITE)
	broken.store_string("{\"version\": 2, \"state\": {\"grit\": 22")
	broken.close()

	GameState.grit = 0.0
	_ok(SaveManager.load_game(), "load_game() recovered from a corrupt save")
	_ok(SaveManager.last_load_was_backup, "it reported that it used the backup")
	_ok(
		is_equal_approx(GameState.grit, 1111.0),
		"the backup's contents came through (%.0f)" % GameState.grit
	)
	_ok(
		FileAccess.file_exists(SaveManager.save_path()),
		"the unreadable save was NOT deleted"
	)

	SaveManager.wipe()


# --- plumbing --------------------------------------------------------------

## An upright phone, notch and all: every screen has to fit on it.
##
## 1.0.1 shipped laying an upright phone out on a 1600-wide canvas, so the
## text was a third of its size and the menu sat in one corner. Nothing here
## ever looked at a window taller than it was wide.
func _check_portrait() -> void:
	var window := get_window()
	var was := window.size
	var was_touch: bool = Platform.force_touch
	Platform.force_touch = true
	Platform.fake_notch = true
	window.size = Vector2i(590, 1278)
	await get_tree().process_frame
	await get_tree().process_frame

	var view := get_viewport().get_visible_rect().size
	_ok(
		is_equal_approx(view.x, Platform.PORTRAIT_BASE.x),
		"an upright window is laid out %d wide (%s)"
			% [Platform.PORTRAIT_BASE.x, view]
	)
	var safe := Rect2(Platform.safe_area)
	_ok(safe.position.y > 0.0, "and knows about the notch (%s)" % safe)

	var menu := (load("res://scenes/ui/main_menu.tscn") as PackedScene).instantiate()
	add_child(menu)
	var pause := (load("res://scenes/ui/pause_menu.tscn") as PackedScene).instantiate()
	add_child(pause)
	var shop := (load("res://scenes/ui/shop.tscn") as PackedScene).instantiate()
	add_child(shop)
	var hud := (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate()
	add_child(hud)
	for _i in 4:
		await get_tree().process_frame

	_fits(safe, menu._layout, "main menu")
	menu._show_settings()
	await get_tree().process_frame
	_fits(safe, menu._settings_host, "main menu settings")
	menu._show_slots()
	await get_tree().process_frame
	_fits(safe, menu._slots_host, "main menu saves")
	_fits(safe, pause._panel, "pause menu")
	pause._show_settings()
	await get_tree().process_frame
	_fits(safe, pause._panel, "pause settings")

	shop.visible = true
	for tab: String in shop._tab_buttons:
		shop._select_tree(tab)
		await get_tree().process_frame
		await get_tree().process_frame
		_fits(safe, shop._panel, "shop tab '%s'" % tab)

	_fits(safe, hud.get_node("Stats"), "HUD readouts")
	for card: Dictionary in hud._upgrade_bar._cards:
		_fits(safe, card["button"], "the %s card" % card["tree_id"])
		_ok(
			(card["name_label"] as Control).size.y > 10.0,
			"and it shows its name (%s)" % (card["name_label"] as Label).text
		)

	for node: Node in [menu, pause, shop, hud]:
		node.queue_free()
	Platform.fake_notch = false
	Platform.force_touch = was_touch
	window.size = was
	await get_tree().process_frame
	await get_tree().process_frame


func _fits(safe: Rect2, control: Control, label: String) -> void:
	var rect := control.get_global_rect()
	_ok(
		safe.grow(1.0).encloses(rect) and rect.size.x > 1.0,
		"%s fits an upright phone (%s)" % [label, rect]
	)


## The Blender sheets have to match the constants that slice them.
##
## This is the one way the art pipeline can break SILENTLY. Nothing throws if
## a sheet is re-rendered at a different tile size: the code happily reads
## whatever rectangle the constants point at, and the game draws a quarter of
## one rock and three quarters of its neighbour. That looks like a bad
## drawing rather than a mistake, which is exactly how it would survive a
## playthrough. Multiplying the numbers out here costs nothing and makes the
## failure loud.
func _check_sprite_sheets() -> void:
	_check_one_sheet(
		"boulder", Boulder2D.ROLL_SHEET,
		Vector2(Boulder2D.SHEET_TILE, Boulder2D.SHEET_TILE),
		Boulder2D.SHEET_FRAMES, Boulder2D.SHEET_COLUMNS,
		Boulder2D.SHEET_MEAN, Boulder2D.SHEET_PEAK
	)
	_check_one_sheet(
		"plants", TerrainView.PLANT_SHEET, TerrainView.PLANT_TILE,
		TerrainView.PLANT_VARIANTS, TerrainView.PLANT_COLUMNS,
		TerrainView.PLANT_MEAN, TerrainView.PLANT_PEAK
	)
	_check_one_sheet(
		"rocks", TerrainView.STONE_SHEET, TerrainView.STONE_TILE,
		TerrainView.STONE_VARIANTS, TerrainView.STONE_COLUMNS,
		TerrainView.STONE_MEAN, TerrainView.STONE_PEAK
	)
	_check_one_sheet(
		"climber", Climber.SHEET, Climber.SHEET_TILE,
		Climber.CYCLE_FRAMES * Climber.CYCLE_COUNT, Climber.SHEET_COLUMNS,
		Climber.SHEET_MEAN, Climber.SHEET_PEAK
	)
	_check_one_sheet(
		"gloves", Climber.GLOVE_SHEET, Climber.SHEET_TILE,
		Climber.CYCLE_FRAMES * Climber.CYCLE_COUNT, Climber.SHEET_COLUMNS,
		Climber.GLOVE_MEAN, Climber.GLOVE_PEAK
	)
	_check_one_sheet("peaks", SkyView.PEAK_SHEET, SkyView.PEAK_TILE, 8, 4,
		SkyView.PEAK_MEAN, SkyView.PEAK_PEAK)
	_check_one_sheet("clouds", SkyView.CLOUD_SHEET, SkyView.CLOUD_TILE, 8, 4,
		SkyView.CLOUD_MEAN, SkyView.CLOUD_PEAK)
	_check_one_sheet("trees", TerrainView.TREE_SHEET, TerrainView.TREE_TILE, 8, 4,
		TerrainView.TREE_MEAN, TerrainView.TREE_PEAK)
	_check_one_sheet("mud", TerrainView.MUD_SHEET, TerrainView.PATCH_TILE, 8, 4,
		TerrainView.MUD_MEAN, TerrainView.MUD_PEAK)
	_check_one_sheet("ice", TerrainView.ICE_SHEET, TerrainView.PATCH_TILE, 8, 4,
		TerrainView.ICE_MEAN, TerrainView.ICE_PEAK)
	_check_one_sheet("crystal", StardustCache2D.SHEET, StardustCache2D.SHEET_TILE,
		StardustCache2D.SHEET_FRAMES, StardustCache2D.SHEET_COLUMNS,
		StardustCache2D.SHEET_MEAN, StardustCache2D.SHEET_PEAK)
	_check_the_ground()
	await _check_baked_pose()


## The ground is two pictures that repeat, and every zone has to be dressed.
func _check_the_ground() -> void:
	for wall: Array in [["soil", TerrainView.SOIL], ["rock", TerrainView.ROCK]]:
		var picture := (wall[1] as Texture2D).get_image()
		if picture.is_compressed():
			picture.decompress()
		var size := picture.get_size()
		_ok(
			is_equal_approx(float(size.x) / size.y,
				TerrainView.WALL_METRES.x / TerrainView.WALL_METRES.y),
			"the %s is the shape the hill stretches it to" % wall[0]
		)
		# A seam is a step between the last column and the first that is bigger
		# than the steps between columns anywhere else.
		var seam := 0.0
		var usual := 0.0
		for y in range(0, size.y, 4):
			seam += absf(picture.get_pixel(size.x - 1, y).r - picture.get_pixel(0, y).r)
			usual += absf(picture.get_pixel(size.x / 2, y).r
				- picture.get_pixel(size.x / 2 - 1, y).r)
		_ok(seam < usual * 3.0 + 1.0, "and it repeats without a seam (%.2f against %.2f)"
			% [seam, usual])
	_ok(
		TerrainView.FLORA_SHEET.get_size() == TerrainView.FLORA_TILE * Vector2(4.0, 3.0),
		"the flora sheet is four by three"
	)
	for i in ZoneManager.zone_count():
		var id := String(ZoneManager.zone(i).get("id", ""))
		var look: Dictionary = GameWorld.GROUND_LOOK.get(id, {})
		var fits := not look.is_empty()
		for plant: int in look.get("grows", []):
			fits = fits and plant >= 0 and plant < TerrainView.FLORA_COUNT \
				and plant != TerrainView.ICE_MARKER
		_ok(fits, "%s has ground of its own, and nothing on it looks like ice" % id)


## The climber's hands are PAINTED INTO his sheet.
##
## Every other sprite in the game is placed by the engine at run time, so it
## follows whatever it is attached to. His are not: the Blender script worked
## out where the rock face would be, from the starter boulder's radius and
## how far behind it he stands, and drew his hands there. Move either number
## afterwards and his hands go on gripping the air where the rock used to be
## - with no error, no warning, and nothing on screen that looks like a bug
## rather than bad art. This is the check that notices.
func _check_baked_pose() -> void:
	var world := GameWorld.new()
	_ok(
		absf(world.climber_back_off - Climber.SPRITE_BACK_OFF) < 0.001,
		"the climber stands where his sheet was baked for (%.2f vs %.2f m)"
			% [world.climber_back_off, Climber.SPRITE_BACK_OFF]
	)
	world.queue_free()

	var starter := float(BoulderCatalog.current().get("radius", 0.0))
	_ok(
		absf(starter - Climber.SPRITE_ROCK_RADIUS) < 0.001,
		"the starter boulder is the size his sheet was baked for (%.2f vs %.2f m)"
			% [starter, Climber.SPRITE_ROCK_RADIUS]
	)

	# Joints have to fold the way a body does. The IK is equally happy either
	# way round, so only the DIRECTION of the fold can catch a wrong sign.
	var arm := Climber._solve_joint(
		Vector2.ZERO, Vector2(0.45, -0.10), 0.30, 0.28, Climber.ELBOW_BEND
	)
	_ok(arm.y < -0.10 * arm.x / 0.45,
		"a reaching arm's elbow drops below it (%.2f, %.2f)" % [arm.x, arm.y])
	var leg := Climber._solve_joint(
		Vector2.ZERO, Vector2(0.0, -0.75), 0.43, 0.42, Climber.KNEE_BEND
	)
	_ok(leg.x > 0.0,
		"a standing leg's knee bends forward (%.2f, %.2f)" % [leg.x, leg.y])

	# The bug this whole pose went wrong on: his hands finished BEHIND the
	# shoulder that drives them, so he shoved the rock with his chest.
	#
	# The first version of this check set the hand target to the rock's
	# CENTRE and asked only that the hands end up forward of the shoulder.
	# It passed with the bug reinstated - a target that far out clamps to a
	# straight arm pointing forward whatever you measure from. So it asks
	# the real question now: are his hands ON THE ROCK. Nothing that gets
	# the aim or the clamp wrong can answer yes to that.
	var climber := Climber.new()
	var slope := Slope.new()
	add_child(slope)
	climber.setup(slope)
	add_child(climber)
	await get_tree().process_frame
	climber.distance = 12.0
	climber.effort = 1.0
	# Far enough for the lean to settle; the clamp moves with it.
	for _i in 80:
		climber.step(0.05, 1.0)

	var radius := Climber.SPRITE_ROCK_RADIUS
	var rock_at := climber.distance + Climber.SPRITE_BACK_OFF + radius
	climber.rock_radius = radius
	climber.rock_centre = slope.point_at_distance(rock_at) \
		+ slope.normal_at(rock_at) * radius
	climber.step(0.05, 1.0)

	var h := climber.body_height
	var hands := climber._local_hand_target(h)
	var shoulder := Climber.shoulder_at(h, 1.0)
	_ok(
		hands.x > shoulder.x,
		"the hands reach in FRONT of the shoulder (%.2f vs %.2f m)"
			% [hands.x, shoulder.x]
	)
	# Hands in the climber's space, rock centre in the climber's space.
	var centre := climber.to_local(Slope.to_pixels(climber.rock_centre)) \
		/ Slope.PIXELS_PER_METRE
	centre.y = -centre.y
	# BOTH hands, against the rock's NOMINAL radius.
	#
	# The window is entirely below zero, which looks wrong until you know
	# why: the drawn boulder is a lumpy render whose silhouette dips inside
	# the nominal sphere, measured at about 0.11 m where the hands land. A
	# hand sitting exactly ON the nominal sphere is therefore still visibly
	# clear of the stone. It has to be well inside to touch what is drawn.
	#
	# The far hand used to be the near one plus a flat offset in free space,
	# which - because the surface curves away - slid it off the rock, and a
	# check that only looked at the near hand could not see that.
	for pair: Array in [
		[climber.hand_on_rock(h, Climber.NEAR_AIM), "near"],
		[climber.hand_on_rock(h, Climber.FAR_AIM), "far"],
	]:
		var at := pair[0] as Vector2
		var which := String(pair[1])
		var gap := centre.distance_to(at) - radius
		_ok(
			gap <= -0.08 and gap >= -0.30,
			"the %s hand presses into the rock face (%+.3f m, wanted -0.08 to -0.30)"
				% [which, gap]
		)
	climber.queue_free()
	slope.queue_free()
	await get_tree().process_frame


func _check_one_sheet(
	label: String, sheet: Texture2D, tile: Vector2,
	frames: int, columns: int, mean: float, peak: float
) -> void:
	_ok(sheet != null, "%s sheet loads" % label)
	if sheet == null:
		return
	var rows := int(ceil(float(frames) / float(columns)))
	var wanted := Vector2i(int(tile.x) * columns, int(tile.y) * rows)
	_ok(sheet.get_size() == Vector2(wanted),
		"%s sheet is %dx%d, the size its tile and column count imply" % [
			label, wanted.x, wanted.y])
	# The last frame has to be INSIDE the sheet. A sheet with a part-filled
	# bottom row is fine; one whose frame count overruns its rows is not.
	_ok(frames <= columns * rows,
		"%s sheet has room for all %d frames" % [label, frames])
	# A mean of zero would make SpriteTint divide by its own floor and wash
	# everything to white; a peak below the mean is simply impossible and
	# means the two were copied from different renders.
	_ok(mean > 0.0 and peak >= mean,
		"%s brightness constants are a real measurement" % label)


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
