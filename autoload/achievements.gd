extends Node
## Achievements. Autoloaded as "Achievements", after Prestige.
##
## Every achievement is "a number reached a threshold", which turns out to be
## enough for all forty-five of them. That means there is no per-achievement
## code anywhere: read_stat() below is the only function that knows how to look
## a statistic up, and adding an achievement is a JSON entry.
##
## Achievements are PERMANENT. They survive a prestige, because they record
## what you have done rather than what you currently have.
##
## CHECKING IS ON A TIMER, NOT PER FRAME
##
## Forty-five threshold tests is nothing, but doing it inside height_changed -
## which fires at 60 Hz - would be forty-five lookups per frame for a result
## that can only change a few times a minute. Twice a second is instant to a
## player and free to the machine.

const DATA_PATH := "res://data/achievements.json"

const CHECK_INTERVAL := 0.5

var categories: Array[Dictionary] = []
var achievements: Array[Dictionary] = []

var _by_id: Dictionary = {}
var _earned: Dictionary = {}  # id -> unix time earned
var _load_errors: Array[String] = []
## Set false by the test harness. Achievements grant Grit and Stardust, so
## leaving them running would quietly add income in the middle of any test that
## sets a known balance and then checks it - which is exactly what happened the
## first time Stage 5's autoloads were added to the Stage 4 suite.
##
## The achievements test turns it back on to check that rewards really are paid.
var auto_check: bool = true

var _timer: float = 0.0
## Set while a load is in progress, so earning an achievement from loaded data
## does not fire a toast for every one at once.
var _quiet: bool = false


func _ready() -> void:
	_load_data()
	EventBus.save_loaded.connect(_on_save_loaded)
	# These three change a statistic the moment they happen, and a player who
	# just reached the summit should not wait half a second to be told.
	EventBus.summit_reached.connect(func(_a: float) -> void: _auto_check())
	EventBus.became_legend.connect(func(_c: int, _p: int) -> void: _auto_check())
	EventBus.cache_found.connect(func(_s: int, _p: Vector2) -> void: _auto_check())


func _process(delta: float) -> void:
	_timer += delta
	if _timer < CHECK_INTERVAL:
		return
	_timer = 0.0
	_auto_check()


func _auto_check() -> void:
	if auto_check:
		check_all()


func _on_save_loaded(_was_backup: bool) -> void:
	# Re-check after a load so a save written by an older build, before an
	# achievement existed, awards it rather than leaving it stranded.
	_auto_check()


# ---------------------------------------------------------------- data loading

func _load_data() -> void:
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		_fail("cannot open %s" % DATA_PATH)
		return
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("%s is not a JSON object" % DATA_PATH)
		return
	var root: Dictionary = parsed

	for raw: Variant in root.get("categories", []):
		if typeof(raw) == TYPE_DICTIONARY:
			categories.append(raw)

	var known_categories: Dictionary = {}
	for category: Dictionary in categories:
		known_categories[String(category.get("id", ""))] = true

	for raw: Variant in root.get("achievements", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var id := String(data.get("id", ""))
		if id.is_empty():
			_fail("achievement with no id")
			continue
		if _by_id.has(id):
			_fail("duplicate achievement id '%s'" % id)
			continue

		data["name"] = String(data.get("name", id))
		data["desc"] = String(data.get("desc", ""))
		data["category"] = String(data.get("category", ""))
		data["stat"] = String(data.get("stat", ""))
		data["at"] = float(data.get("at", 1.0))
		data["hidden"] = bool(data.get("hidden", false))
		if typeof(data.get("reward")) != TYPE_DICTIONARY:
			data["reward"] = {}

		if not known_categories.has(String(data["category"])):
			_fail("achievement '%s' is in unknown category '%s'"
				% [id, data["category"]])
		if String(data["stat"]).is_empty():
			_fail("achievement '%s' names no stat" % id)

		achievements.append(data)
		_by_id[id] = data


func _fail(message: String) -> void:
	_load_errors.append(message)
	push_error("Achievements: %s" % message)


func load_errors() -> Array[String]:
	return _load_errors.duplicate()


# ---------------------------------------------------------- the stat resolver

## Look up a statistic by name. THE ONE PLACE that knows how.
##
## An unknown name returns 0.0 rather than erroring, because an achievement
## referring to a statistic that no longer exists should quietly never be
## earned rather than break the game - but validate.gd fails the build if any
## achievement names a stat this function does not handle, so it cannot happen
## by accident.
func read_stat(stat: String) -> float:
	match stat:
		"best_height":
			return GameState.best_height
		"total_runs":
			return float(GameState.total_runs)
		"total_play_time":
			return GameState.total_play_time
		"lifetime_grit":
			return GameState.lifetime_grit
		"lifetime_slips":
			return float(GameState.lifetime_slips)
		"lifetime_climbed":
			return GameState.lifetime_climbed
		"stardust":
			return float(GameState.stardust)
		"lifetime_stardust":
			return float(GameState.lifetime_stardust)
		"legend_count":
			return float(GameState.legend_count)
		"legend_points":
			return float(GameState.legend_points)
		"milestones_claimed":
			return float(GameState.milestones_claimed)
		"camps_unlocked":
			return float(GameState.camps_unlocked)
		"boulders_unlocked":
			return float(GameState.boulders_unlocked.size())
		"upgrade_levels":
			return float(UpgradeManager.total_levels())
		"helper_types":
			# How many DIFFERENT helpers you own, not how many levels.
			var types := 0
			for up: Dictionary in UpgradeManager.upgrades_in_tree("helpers"):
				if UpgradeManager.level_of(String(up["id"])) > 0:
					types += 1
			return float(types)
		"zones_reached":
			return float(ZoneManager.index_at_height(GameState.best_height) + 1)
		"powers_won":
			return float(GameState.powers_unlocked.size())
		"cosmetics_owned":
			return float(Cosmetics.owned_count())
		"achievements_earned":
			return float(earned_count())
		_:
			# Anything else is an open-ended counter from GameState.bump().
			return GameState.counter_of(stat)


## Every stat name this resolver handles explicitly. Used by validate.gd; the
## counter fallback means anything not listed still resolves, so the test
## checks that each achievement's stat is either here or a known counter.
func known_stats() -> Array[String]:
	return [
		"best_height", "total_runs", "total_play_time", "lifetime_grit",
		"lifetime_slips", "lifetime_climbed", "stardust", "lifetime_stardust",
		"legend_count", "legend_points", "milestones_claimed", "camps_unlocked",
		"boulders_unlocked", "upgrade_levels", "helper_types", "zones_reached",
		"cosmetics_owned", "achievements_earned", "powers_won",
	]


## Counter names the game actually bumps. Together with known_stats() this is
## the complete set an achievement may reference.
func known_counters() -> Array[String]:
	return [
		"caches_found", "second_winds", "lightning_survived", "rocks_released",
		"wind_gusts", "mud_crossed", "ice_crossed", "events_seen", "summits",
		"rockslides", "powers_used",
	]


# ------------------------------------------------------------------- queries

func count() -> int:
	return achievements.size()


func definition(id: String) -> Dictionary:
	return _by_id.get(id, {})


func is_earned(id: String) -> bool:
	return _earned.has(id)


func earned_count() -> int:
	return _earned.size()


func earned_at(id: String) -> int:
	return int(_earned.get(id, 0))


func in_category(category_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for data: Dictionary in achievements:
		if String(data["category"]) == category_id:
			result.append(data)
	return result


## Progress toward `id` as 0..1. Lets the UI show a bar rather than a blank.
func progress_of(id: String) -> float:
	var data := definition(id)
	if data.is_empty():
		return 0.0
	if is_earned(id):
		return 1.0
	var target := float(data["at"])
	if target <= 0.0:
		return 0.0
	return clampf(read_stat(String(data["stat"])) / target, 0.0, 1.0)


## "340 / 700 m" style progress text, formatted for the stat's own units.
func progress_text(id: String) -> String:
	var data := definition(id)
	if data.is_empty():
		return ""
	var stat := String(data["stat"])
	var have := read_stat(stat)
	var target := float(data["at"])
	if stat == "best_height" or stat == "lifetime_climbed":
		return "%s / %s" % [Num.format_height(have), Num.format_height(target)]
	if stat == "total_play_time":
		return "%s / %s" % [Num.format_duration(have), Num.format_duration(target)]
	return "%s / %s" % [Num.format(have), Num.format(target)]


## What an achievement says before it is earned. Hidden ones keep their secret.
func display_name(id: String) -> String:
	var data := definition(id)
	if data.is_empty():
		return id
	if bool(data["hidden"]) and not is_earned(id):
		return "???"
	return String(data["name"])


func display_desc(id: String) -> String:
	var data := definition(id)
	if data.is_empty():
		return ""
	if bool(data["hidden"]) and not is_earned(id):
		return "Hidden. You will know it when you do it."
	return String(data["desc"])


## One-line summary of a reward, or "" for none.
func reward_text(id: String) -> String:
	var reward: Dictionary = definition(id).get("reward", {})
	var parts: Array[String] = []
	if reward.has("grit"):
		parts.append("%s Grit" % Num.format(float(reward["grit"])))
	if reward.has("stardust"):
		parts.append("%d Stardust" % int(reward["stardust"]))
	return "  ".join(parts)


# ------------------------------------------------------------------ checking

## Test every unearned achievement. Cheap; called twice a second.
func check_all() -> void:
	for data: Dictionary in achievements:
		var id := String(data["id"])
		if _earned.has(id):
			continue
		if read_stat(String(data["stat"])) >= float(data["at"]):
			_grant(id, data)


func _grant(id: String, data: Dictionary) -> void:
	_earned[id] = int(Time.get_unix_time_from_system())

	var reward: Dictionary = data["reward"]
	if reward.has("grit"):
		var grit := float(reward["grit"])
		GameState.grit += grit
		GameState.lifetime_grit += grit
	if reward.has("stardust"):
		GameState.award_stardust(int(reward["stardust"]))

	if _quiet:
		return
	EventBus.achievement_unlocked.emit(
		id, String(data["name"]), String(data["desc"])
	)


# ------------------------------------------------------------- save / load

func to_dict() -> Dictionary:
	return { "earned": _earned }


func from_dict(data: Dictionary) -> void:
	_earned.clear()
	var earned: Variant = data.get("earned", {})
	if typeof(earned) == TYPE_DICTIONARY:
		for key: Variant in (earned as Dictionary):
			var id := String(key)
			if _by_id.has(id):  # dropped since the save was written
				_earned[id] = int((earned as Dictionary)[key])

	# CATCH-UP PASS. Anything the loaded state already qualifies for is granted
	# here - so a save written by a build from before an achievement existed
	# awards it on the next load rather than leaving it stranded forever.
	#
	# Silently: a player loading a save should not be buried in forty-five
	# toasts. And skipped entirely when the test harness has turned auto_check
	# off, because this pays Grit and would perturb any test that loads a save
	# and then checks the balance.
	if not auto_check:
		return
	_quiet = true
	check_all()
	_quiet = false


## For "New Game" and for tests. Achievements are not reset by prestige.
func reset_all() -> void:
	_earned.clear()
