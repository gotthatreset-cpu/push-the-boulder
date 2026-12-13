extends Node
## UpgradeManager - owns upgrade levels, costs, and the stat block they feed.
## Autoloaded as "UpgradeManager", after GameState.
##
## Design notes worth knowing before editing:
##
## 1. The BASE value of every stat is read out of GameState at boot, not
##    duplicated here. GameState's `var` declarations are the single source of
##    truth for "what the climb feels like with nothing bought", and this file
##    only describes how upgrades move those numbers. Adding a stat means adding
##    one var to GameState and one name to STAT_NAMES.
##
## 2. recompute() is a full rebuild from level 0 every time, never an
##    incremental patch. Rebuilding ~44 upgrades is microseconds and it means a
##    refund, a load, or a Stage-4 prestige reset can never leave a stat
##    holding a stale bonus.
##
## 3. Effects apply in two passes - every `add` and then every `mult` - so the
##    result does not depend on the order upgrades happen to sit in the JSON.

const DATA_PATH := "res://data/upgrades.json"

## Every stat an upgrade is allowed to touch. Each name must exist as a float
## var on GameState; tools/validate.gd checks that.
const STAT_NAMES: Array[String] = [
	"push_force_mult",
	"slip_danger_mult",
	"brace_fraction",
	"stamina_max",
	"stamina_drain_mult",
	"known_ground_drain_mult",
	"low_stamina_drain_mult",
	"second_wind_chance",
	"slip_resistance",
	"slip_severity_mult",
	"rollback_limit",
	"reach",
	"push_walk_speed",
	"grit_mult",
	"milestone_grit_mult",
	"helper_push_force",
	"idle_grit_rate",
]

## Hard limits applied after all effects. These exist for two reasons: some
## stats are probabilities and must stay in [0, 1], and some would break the
## feel of the game long before they broke the maths (a 5 m reach would have you
## pushing the rock from across the path).
const STAT_CLAMPS: Dictionary = {
	# Never all of it: a rock that does not creep back is not a threat.
	"brace_fraction": Vector2(0.0, 0.92),
	"low_stamina_drain_mult": Vector2(0.3, 1.0),
	"known_ground_drain_mult": Vector2(0.2, 1.0),
	"second_wind_chance": Vector2(0.0, 0.87),
	"slip_resistance": Vector2(0.0, 0.9),
	"slip_severity_mult": Vector2(0.13, 1.0),
	"slip_danger_mult": Vector2(0.2, 1.0),
	"stamina_drain_mult": Vector2(0.2, 2.0),
	"reach": Vector2(0.8, 2.1),
	"push_walk_speed": Vector2(0.5, 6.0),
	# Helpers assist; they must never replace you. The ceiling here is well
	# under the player's own fully-upgraded push, and validate.gd checks that.
	"helper_push_force": Vector2(0.0, 16000.0),
	"idle_grit_rate": Vector2(0.0, 1800.0),
}

## PACING RULE (from the brief: "no single purchase should more than double
## your income or height"). We enforce something stricter and easier to reason
## about: one level of one upgrade may not move a stat by more than a quarter
## of that stat's reference value. validate.gd checks every upgrade against
## this, so the curve cannot be wrecked by editing the JSON alone.
const PACING_MAX_SINGLE_GAIN := 0.25

var trees: Array[Dictionary] = []
var upgrades: Array[Dictionary] = []

var _by_id: Dictionary = {}
var _by_tree: Dictionary = {}
var _levels: Dictionary = {}  # id (String) -> level (int)
var _bases: Dictionary = {}  # stat name (String) -> base value (float)
var _load_errors: Array[String] = []

## Set while preview_next_level() is speculatively applying a level it is about
## to undo. Without it the shop's own hover preview would fire two
## stats_recomputed signals per frame and every listener would churn.
var _quiet := false


func _ready() -> void:
	# Capture the untouched baseline before anything can modify it.
	for stat: String in STAT_NAMES:
		_bases[stat] = float(GameState.get(stat))
	_load_data()
	recompute()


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

	for raw: Variant in root.get("trees", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var tree: Dictionary = raw
		tree["growth"] = float(tree.get("growth", 1.15))
		trees.append(tree)
		_by_tree[String(tree.get("id", ""))] = [] as Array[Dictionary]

	for raw: Variant in root.get("upgrades", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var up: Dictionary = raw
		var id := String(up.get("id", ""))
		if id.is_empty():
			_fail("upgrade with no id")
			continue
		if _by_id.has(id):
			_fail("duplicate upgrade id '%s'" % id)
			continue
		var tree_id := String(up.get("tree", ""))
		if not _by_tree.has(tree_id):
			_fail("upgrade '%s' names unknown tree '%s'" % [id, tree_id])
			continue

		# Normalise once at load so every reader can assume the shape.
		up["max_level"] = int(up.get("max_level", 1))
		up["base_cost"] = float(up.get("base_cost", 1.0))
		up["growth"] = float(up.get("growth", _tree_growth(tree_id)))
		up["name"] = String(up.get("name", id))
		up["desc"] = String(up.get("desc", ""))

		var effects: Array[Dictionary] = []
		for e_raw: Variant in up.get("effects", []):
			if typeof(e_raw) != TYPE_DICTIONARY:
				continue
			var e: Dictionary = e_raw
			var stat := String(e.get("stat", ""))
			if not STAT_NAMES.has(stat):
				_fail("upgrade '%s' touches unknown stat '%s'" % [id, stat])
				continue
			var op := String(e.get("op", "add"))
			if op != "add" and op != "mult":
				_fail("upgrade '%s' uses unknown op '%s'" % [id, op])
				continue
			effects.append({ "stat": stat, "op": op, "value": float(e.get("value", 0.0)) })
		up["effects"] = effects

		_by_id[id] = up
		upgrades.append(up)
		var bucket: Array[Dictionary] = _by_tree[tree_id]
		bucket.append(up)
		_levels[id] = 0

	# Second pass: prerequisites can only be checked once every id is known.
	for up: Dictionary in upgrades:
		var req: Variant = up.get("requires")
		if req == null:
			continue
		if typeof(req) != TYPE_DICTIONARY:
			_fail("upgrade '%s' has a malformed 'requires'" % up["id"])
			continue
		var req_id := String((req as Dictionary).get("upgrade", ""))
		if not _by_id.has(req_id):
			_fail("upgrade '%s' requires unknown '%s'" % [up["id"], req_id])


func _fail(message: String) -> void:
	_load_errors.append(message)
	push_error("UpgradeManager: %s" % message)


func _tree_growth(tree_id: String) -> float:
	for tree: Dictionary in trees:
		if String(tree.get("id", "")) == tree_id:
			return float(tree.get("growth", 1.15))
	return 1.15


func load_errors() -> Array[String]:
	return _load_errors.duplicate()


# ------------------------------------------------------------------- accessors

func has_upgrade(id: String) -> bool:
	return _by_id.has(id)


func definition(id: String) -> Dictionary:
	return _by_id.get(id, {})


func upgrades_in_tree(tree_id: String) -> Array[Dictionary]:
	return _by_tree.get(tree_id, [] as Array[Dictionary])


func level_of(id: String) -> int:
	return int(_levels.get(id, 0))


func max_level_of(id: String) -> int:
	return int(definition(id).get("max_level", 0))


func is_maxed(id: String) -> bool:
	return level_of(id) >= max_level_of(id)


func total_levels() -> int:
	var sum := 0
	for level: int in _levels.values():
		sum += level
	return sum


func base_of(stat: String) -> float:
	return float(_bases.get(stat, 0.0))


# ----------------------------------------------------------------------- costs

## Cost of the NEXT level of `id`, or -1.0 if it is already maxed.
func cost_of(id: String) -> float:
	var level := level_of(id)
	if level >= max_level_of(id):
		return -1.0
	return cost_at_level(id, level)


## Cost of buying the level that takes you from `level` to `level + 1`.
## Level 0 costs exactly base_cost.
func cost_at_level(id: String, level: int) -> float:
	var up := definition(id)
	if up.is_empty():
		return -1.0
	var raw: float = float(up["base_cost"]) * pow(float(up["growth"]), float(level))
	return maxf(1.0, roundf(raw))


## Total Grit to take `id` from its current level to full.
func cost_to_max(id: String) -> float:
	var sum := 0.0
	for level: int in range(level_of(id), max_level_of(id)):
		sum += cost_at_level(id, level)
	return sum


# ------------------------------------------------------------------- unlocking

## Why `id` cannot be bought yet, as a player-facing string. Empty means the
## only thing standing between you and it is Grit.
func lock_reason(id: String) -> String:
	var up := definition(id)
	if up.is_empty():
		return "unknown upgrade"

	var unlock: Variant = up.get("unlock")
	if typeof(unlock) == TYPE_DICTIONARY:
		var needed := float((unlock as Dictionary).get("best_height", 0.0))
		if GameState.best_height < needed:
			return "Reach %s" % Num.format_mark(needed)

	var req: Variant = up.get("requires")
	if typeof(req) == TYPE_DICTIONARY:
		var req_id := String((req as Dictionary).get("upgrade", ""))
		var req_level := int((req as Dictionary).get("level", 1))
		if level_of(req_id) < req_level:
			var req_name := String(definition(req_id).get("name", req_id))
			return "Needs %s %d" % [req_name, req_level]

	return ""


func is_unlocked(id: String) -> bool:
	return lock_reason(id).is_empty()


func can_buy(id: String) -> bool:
	if is_maxed(id) or not is_unlocked(id):
		return false
	var cost := cost_of(id)
	return cost >= 0.0 and GameState.grit >= cost


# ------------------------------------------------------------------- purchasing

func buy(id: String) -> bool:
	if not can_buy(id):
		return false
	var cost := cost_of(id)
	if not GameState.spend_grit(cost):
		return false
	_levels[id] = level_of(id) + 1
	recompute()
	EventBus.upgrade_purchased.emit(id, level_of(id))
	return true


## Buy as many levels of `id` as the current Grit allows, up to `limit`
## (-1 for "as many as possible"). Returns how many levels were bought.
func buy_many(id: String, limit: int = -1) -> int:
	var bought := 0
	while (limit < 0 or bought < limit) and can_buy(id):
		if not buy(id):
			break
		bought += 1
	return bought


# ---------------------------------------------------------------------- stats

## Rebuild the whole stat block from level 0. Cheap; call it freely.
func recompute() -> void:
	var values: Dictionary = {}
	for stat: String in STAT_NAMES:
		values[stat] = base_of(stat)

	# Pass 1: additive.
	for up: Dictionary in upgrades:
		var level := level_of(String(up["id"]))
		if level <= 0:
			continue
		for e: Dictionary in up["effects"]:
			if String(e["op"]) != "add":
				continue
			var stat := String(e["stat"])
			values[stat] = float(values[stat]) + float(e["value"]) * float(level)

	# Pass 2: multiplicative.
	for up: Dictionary in upgrades:
		var level := level_of(String(up["id"]))
		if level <= 0:
			continue
		for e: Dictionary in up["effects"]:
			if String(e["op"]) != "mult":
				continue
			var stat := String(e["stat"])
			values[stat] = float(values[stat]) * pow(float(e["value"]), float(level))

	for stat: String in STAT_NAMES:
		var v := float(values[stat])
		if STAT_CLAMPS.has(stat):
			var range_: Vector2 = STAT_CLAMPS[stat]
			v = clampf(v, range_.x, range_.y)
		GameState.set(stat, v)

	if not _quiet:
		EventBus.stats_recomputed.emit()


## What `id`'s next level would do, in plain words: "Pushes 5% harder".
func preview_next_level(id: String) -> Array[String]:
	var lines: Array[String] = []
	for change: Dictionary in next_level_gains(id):
		lines.append(String(change["gives"]))
	return lines


## The same, one StatInfo.gain() per stat it moves. Computed by diffing the
## real stat block, so it can never disagree with what buying actually does.
## Empty when maxed, or when a stat is already as good as it can get.
func next_level_gains(id: String) -> Array[Dictionary]:
	if definition(id).is_empty() or is_maxed(id):
		return []
	return _gains(id, level_of(id), level_of(id) + 1)


## What all the levels bought so far are giving.
func total_gains(id: String) -> Array[Dictionary]:
	if definition(id).is_empty() or level_of(id) <= 0:
		return []
	return _gains(id, 0, level_of(id))


func _gains(id: String, from_level: int, to_level: int) -> Array[Dictionary]:
	var held := level_of(id)
	var was_quiet := _quiet
	_quiet = true
	var before := _stats_with(id, from_level)
	var after := _stats_with(id, to_level)
	_stats_with(id, held)
	_quiet = was_quiet

	var own_push := StatInfo.own_push(
		float(before["push_force_mult"]) * GameState.legend_push_mult)
	var gains: Array[Dictionary] = []
	# In the upgrade's own order: the first effect is what it is mostly for.
	for e: Dictionary in definition(id)["effects"]:
		var stat := String(e["stat"])
		var was := float(before[stat])
		var now := float(after[stat])
		if not is_equal_approx(was, now):
			gains.append(StatInfo.gain(stat, was, now, own_push))
	return gains


func _stats_with(id: String, level: int) -> Dictionary:
	_levels[id] = level
	recompute()
	var stats: Dictionary = {}
	for stat: String in STAT_NAMES:
		stats[stat] = float(GameState.get(stat))
	return stats


## The pacing audit, as data rather than prose. For each upgrade, the largest
## fractional move any single level makes to any stat. validate.gd fails the
## build if any entry exceeds PACING_MAX_SINGLE_GAIN.
func pacing_audit() -> Array[Dictionary]:
	var report: Array[Dictionary] = []
	for up: Dictionary in upgrades:
		var worst := 0.0
		var worst_stat := ""
		for e: Dictionary in up["effects"]:
			var stat := String(e["stat"])
			var value := float(e["value"])
			var gain := 0.0
			if String(e["op"]) == "mult":
				gain = absf(value - 1.0)
			else:
				gain = absf(value) / maxf(_pacing_reference(stat), 0.0001)
			if gain > worst:
				worst = gain
				worst_stat = stat
		report.append({ "id": String(up["id"]), "gain": worst, "stat": worst_stat })
	return report


## What "100% of this stat" means for pacing purposes. Usually the baseline,
## but stats that start at zero (slip resistance, second wind) are measured
## against the ceiling they are allowed to reach instead.
func _pacing_reference(stat: String) -> float:
	var base := base_of(stat)
	if base > 0.0:
		return base
	if STAT_CLAMPS.has(stat):
		var range_: Vector2 = STAT_CLAMPS[stat]
		return range_.y - range_.x
	return 1.0


# ------------------------------------------------------------- save / load

func to_dict() -> Dictionary:
	# Only non-zero levels are written, so the save stays small and adding
	# upgrades never invalidates an old save.
	var owned: Dictionary = {}
	for id: String in _levels:
		var level: int = _levels[id]
		if level > 0:
			owned[id] = level
	return { "levels": owned }


func from_dict(data: Dictionary) -> void:
	for id: String in _levels:
		_levels[id] = 0
	var owned: Variant = data.get("levels", {})
	if typeof(owned) == TYPE_DICTIONARY:
		for id: Variant in (owned as Dictionary):
			var key := String(id)
			if not _by_id.has(key):
				continue  # upgrade removed since the save was written
			_levels[key] = clampi(int((owned as Dictionary)[id]), 0, max_level_of(key))
	recompute()


## Stage 4 prestige hook: wipe every level but keep the definitions.
func reset_all() -> void:
	for id: String in _levels:
		_levels[id] = 0
	recompute()
