extends Node
## ZoneManager - which part of the mountain you are on, and what that means.
## Autoloaded as "ZoneManager", after GameState.
##
## This file is deliberately only DATA AND LOGIC. It owns no scene nodes, so it
## works identically in a headless test and in the real game. The two things
## that need a scene live elsewhere and read from here:
##
##   scripts/world/zone_visuals.gd   fog, sky, light, colour grading
##   scripts/world/zone_hazards.gd   wind gusts and lightning
##
## Zones are keyed on HEIGHT, not distance along the path, because height is
## what the HUD shows and what the economy pays for.

const DATA_PATH := "res://data/zones.json"

## Zones blend into each other over this many metres below a boundary, so the
## seam is a transition rather than a step. Short enough that the middle of a
## zone still looks unambiguously like itself.
const TRANSITION_METRES := 30.0

var zones: Array[Dictionary] = []
var summit_height: float = 4000.0
## How much harder a push is at the very top. See "effort" in zones.json.
var summit_effort: float = 1.0

var current_index: int = 0

var _load_errors: Array[String] = []
var _last_emitted: int = -1


func _ready() -> void:
	_load_data()
	EventBus.height_changed.connect(_on_height_changed)
	EventBus.run_started.connect(_on_run_started)
	# Announce the starting zone once, so listeners that came up before us are
	# not left showing a blank zone name.
	_set_index(0, true)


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

	summit_height = float(root.get("summit_height", 4000.0))
	summit_effort = float(root.get("summit_effort", 1.0))

	var previous := -INF
	for raw: Variant in root.get("zones", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var zone: Dictionary = raw
		var id := String(zone.get("id", ""))
		if id.is_empty():
			_fail("zone with no id")
			continue

		# Normalise once so every reader can assume the shape is complete.
		zone["name"] = String(zone.get("name", id))
		zone["mood"] = String(zone.get("mood", "calm"))
		zone["start_height"] = float(zone.get("start_height", 0.0))
		zone["incline_scale"] = float(zone.get("incline_scale", 1.0))
		zone["gravity_scale"] = float(zone.get("gravity_scale", 1.0))
		zone["effort"] = maxf(float(zone.get("effort", 1.0)), 0.01)
		if typeof(zone.get("hazards")) != TYPE_DICTIONARY:
			zone["hazards"] = {}
		if typeof(zone.get("wind")) != TYPE_DICTIONARY:
			zone["wind"] = {}
		if typeof(zone.get("lightning")) != TYPE_DICTIONARY:
			zone["lightning"] = {}

		if float(zone["start_height"]) <= previous:
			_fail("zone '%s' starts at %.0f m, not above the previous zone"
				% [id, float(zone["start_height"])])
		previous = float(zone["start_height"])

		zones.append(zone)

	if zones.is_empty():
		_fail("no zones loaded")


func _fail(message: String) -> void:
	_load_errors.append(message)
	push_error("ZoneManager: %s" % message)


func load_errors() -> Array[String]:
	return _load_errors.duplicate()


# ------------------------------------------------------------------- accessors

func zone_count() -> int:
	return zones.size()


func zone(index: int) -> Dictionary:
	if zones.is_empty():
		return {}
	return zones[clampi(index, 0, zones.size() - 1)]


func current() -> Dictionary:
	return zone(current_index)


func zone_name(index: int) -> String:
	return String(zone(index).get("name", ""))


## Index of the zone that owns `height`. Heights below the first zone's start
## belong to the first zone; above the last, the last.
func index_at_height(height: float) -> int:
	var result := 0
	for i: int in zones.size():
		if height >= float(zones[i]["start_height"]):
			result = i
		else:
			break
	return result


## Metres from `height` to the next zone boundary, or -1.0 at the top zone.
func metres_to_next_zone(height: float) -> float:
	var i := index_at_height(height)
	if i >= zones.size() - 1:
		return -1.0
	return float(zones[i + 1]["start_height"]) - height


## How far through the current zone `height` is, as 0..1. The top zone has no
## upper bound, so it measures progress toward the summit instead.
func progress_through_zone(height: float) -> float:
	var i := index_at_height(height)
	var from := float(zones[i]["start_height"])
	var to := summit_height if i >= zones.size() - 1 \
		else float(zones[i + 1]["start_height"])
	if to <= from:
		return 1.0
	return clampf((height - from) / (to - from), 0.0, 1.0)


# ------------------------------------------------------------------- blending

## The visual mix at `height`: which two zones to interpolate and by how much.
## `t` is 0.0 for "purely zone `from`" and 1.0 for "purely zone `to`".
##
## Blending happens only in the TRANSITION_METRES below a boundary. Lerping
## across a whole zone would mean you never actually see any zone's own look.
func blend_at_height(height: float) -> Dictionary:
	var i := index_at_height(height)
	if i >= zones.size() - 1:
		return { "from": i, "to": i, "t": 0.0 }
	var boundary := float(zones[i + 1]["start_height"])
	var distance := boundary - height
	if distance > TRANSITION_METRES:
		return { "from": i, "to": i, "t": 0.0 }
	return {
		"from": i,
		"to": i + 1,
		"t": clampf(1.0 - distance / TRANSITION_METRES, 0.0, 1.0),
	}


# ------------------------------------------------- per-zone physics modifiers

## Gravity multiplier at `height`, blended across boundaries so the boulder's
## weight does not change in one frame as you cross into low gravity.
func gravity_scale_at_height(height: float) -> float:
	return _blended_number(height, "gravity_scale", 1.0)


## How much harder it is to push at `height` than at the bottom. Rises by the
## same PROPORTION each metre through a zone, because what it is up against -
## the upgrades - multiplies too.
func effort_at_height(height: float) -> float:
	if zones.is_empty():
		return 1.0
	var i := index_at_height(height)
	var from := float(zones[i]["effort"])
	var to := summit_effort if i >= zones.size() - 1 \
		else float(zones[i + 1]["effort"])
	return from * pow(to / from, progress_through_zone(height))


## Multiplier on the path's base incline. The force needed to climb goes with
## sin(incline), so this is the strongest difficulty lever in the data file.
func incline_scale_at_height(height: float) -> float:
	return _blended_number(height, "incline_scale", 1.0)


func _blended_number(height: float, key: String, fallback: float) -> float:
	if zones.is_empty():
		return fallback
	var mix := blend_at_height(height)
	var a := float(zone(int(mix["from"])).get(key, fallback))
	var b := float(zone(int(mix["to"])).get(key, fallback))
	return lerpf(a, b, float(mix["t"]))


## Chance per 8 m segment that `hazard` is placed, for the zone at `height`.
## Not blended: a hazard either spawns or it does not, and a half-spawned mud
## patch is not a thing.
func hazard_chance(height: float, hazard: String) -> float:
	var hazards: Dictionary = zone(index_at_height(height)).get("hazards", {})
	return clampf(float(hazards.get(hazard, 0.0)), 0.0, 1.0)


## Every placed-hazard name any zone uses. The chunk builder iterates this
## rather than hard-coding a list, so adding a hazard to the JSON is enough.
func hazard_names() -> Array[String]:
	var names: Array[String] = []
	for z: Dictionary in zones:
		for key: Variant in (z.get("hazards", {}) as Dictionary):
			var name := String(key)
			if not names.has(name):
				names.append(name)
	return names


# --------------------------------------------------------------- run tracking

func _on_run_started() -> void:
	_set_index(index_at_height(GameState.altitude()), true)


## Keyed on ALTITUDE, not on the signal's run height. A run that starts at a
## Stage 4 checkpoint half way up the Glacier must stay in the Glacier.
func _on_height_changed(_run_height: float) -> void:
	var i := index_at_height(GameState.altitude())
	if i != current_index:
		_set_index(i, false)


func _set_index(index: int, force: bool) -> void:
	current_index = clampi(index, 0, maxi(zones.size() - 1, 0))
	if force or current_index != _last_emitted:
		_last_emitted = current_index
		EventBus.zone_changed.emit(current_index, zone_name(current_index))
