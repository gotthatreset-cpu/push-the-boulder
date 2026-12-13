extends Node
## BoulderCatalog - the five boulders, which one you are pushing, and what
## that costs you. Autoloaded as "BoulderCatalog", after GameState.
##
## The stat side of a boulder goes through GameState's non-upgrade modifiers
## (boulder_grit_mult, boulder_slip_mult) rather than the stat block, because
## UpgradeManager rebuilds that block from level 0 on every purchase and would
## wipe anything it did not put there itself.
##
## The physical side - mass, radius, friction, material - is pushed onto the
## Boulder node, which re-derives its mesh and collision shape from the radius.

const DATA_PATH := "res://data/boulders.json"

var boulders: Array[Dictionary] = []

var _by_id: Dictionary = {}
var _load_errors: Array[String] = []

signal boulder_changed(id: String)
signal boulder_unlocked(id: String)


func _ready() -> void:
	_load_data()
	EventBus.height_changed.connect(_on_height_changed)
	# A fresh game has only Granite; a loaded one may have more.
	refresh_unlocks()
	apply_modifiers()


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

	for raw: Variant in (parsed as Dictionary).get("boulders", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var id := String(data.get("id", ""))
		if id.is_empty():
			_fail("boulder with no id")
			continue
		if _by_id.has(id):
			_fail("duplicate boulder id '%s'" % id)
			continue

		data["name"] = String(data.get("name", id))
		data["desc"] = String(data.get("desc", ""))
		data["mass"] = float(data.get("mass", 900.0))
		data["radius"] = float(data.get("radius", 1.35))
		data["friction"] = float(data.get("friction", 1.0))
		data["grit_mult"] = float(data.get("grit_mult", 1.0))
		data["slip_mult"] = float(data.get("slip_mult", 1.0))
		if typeof(data.get("unlock")) != TYPE_DICTIONARY:
			data["unlock"] = {}

		boulders.append(data)
		_by_id[id] = data

	if boulders.is_empty():
		_fail("no boulders loaded")


func _fail(message: String) -> void:
	_load_errors.append(message)
	push_error("BoulderCatalog: %s" % message)


func load_errors() -> Array[String]:
	return _load_errors.duplicate()


# ------------------------------------------------------------------- accessors

func count() -> int:
	return boulders.size()


func definition(id: String) -> Dictionary:
	return _by_id.get(id, {})


func current() -> Dictionary:
	var data := definition(GameState.boulder_id)
	if data.is_empty() and not boulders.is_empty():
		# The save named a boulder this build no longer has.
		return boulders[0]
	return data


func is_unlocked(id: String) -> bool:
	return GameState.boulders_unlocked.has(id)


## Why `id` is not available yet, as a player-facing string. Empty means it is.
func lock_reason(id: String) -> String:
	if is_unlocked(id):
		return ""
	var unlock: Dictionary = definition(id).get("unlock", {})
	if unlock.has("best_height"):
		return "Reach %s" % Num.format_mark(float(unlock["best_height"]))
	if unlock.has("legend"):
		var needed := int(unlock["legend"])
		return "Become a Legend %s" % ("once" if needed == 1 else "%d times" % needed)
	return "Locked"


# ------------------------------------------------------------------ unlocking

func _on_height_changed(_height: float) -> void:
	refresh_unlocks()


## Grant anything the player now qualifies for. Public because Prestige calls it: becoming a Legend is what unlocks Crystal and the Meteorite. Cheap enough to call often;
## only emits when something actually changes.
func refresh_unlocks() -> void:
	for data: Dictionary in boulders:
		var id := String(data["id"])
		if is_unlocked(id):
			continue
		var unlock: Dictionary = data["unlock"]
		var qualified := true
		if unlock.has("best_height") \
				and GameState.best_height < float(unlock["best_height"]):
			qualified = false
		if unlock.has("legend") and GameState.legend_count < int(unlock["legend"]):
			qualified = false
		if qualified:
			GameState.boulders_unlocked.append(id)
			boulder_unlocked.emit(id)
			EventBus.boulder_unlocked.emit(id, String(data["name"]))


# -------------------------------------------------------------------- selection

## Switch boulders. Returns false if it is locked or unknown. The change takes
## effect on the next run, not mid-climb - swapping the rock out from under
## your hands would be absurd.
func select(id: String) -> bool:
	if not _by_id.has(id) or not is_unlocked(id):
		return false
	if GameState.boulder_id == id:
		return true
	GameState.boulder_id = id
	apply_modifiers()
	boulder_changed.emit(id)
	return true


## Push the stat side onto GameState. Safe to call at any time.
func apply_modifiers() -> void:
	var data := current()
	GameState.boulder_grit_mult = float(data.get("grit_mult", 1.0))
	GameState.boulder_slip_mult = float(data.get("slip_mult", 1.0))


## Push the physical side onto a Boulder node. Called by RunController at the
## start of every run, before the rock is placed.
func apply_to(boulder: Boulder2D) -> void:
	if boulder == null:
		return
	var data := current()
	if data.is_empty():
		return
	boulder.base_mass = float(data["mass"])
	boulder.roll_damp = float(data["friction"]) * 0.25
	boulder.slope_grip = float(data["friction"])
	# Setting radius re-derives the drawn size and the mass together.
	boulder.radius = float(data["radius"])
	var body := body_colour(String(data["id"]))
	boulder.set_colours(body, body.darkened(0.30), body.lightened(0.22))
	boulder.kind = String(data["id"])
	boulder.glow = glow_colour(String(data["id"]))


## The colour a boulder is drawn in, from the catalogue data.
##
## The 3D build built a whole StandardMaterial3D here - triplanar mapping, a
## normal map, a roughness map. In 2D a rock is a filled circle, so the only
## thing the catalogue still has to say about it is its colour, and the rest
## of that function went away with the dimension.
func body_colour(id: String) -> Color:
	var data := definition(id)
	var hex := String(data.get("colour", ""))
	if hex.is_valid_html_color():
		return Color(hex)
	return Color(0.47, 0.45, 0.43)


## The light a boulder gives off, strength in alpha. Most give off none.
##
## The file's colours were written for a 3D material, where they were ADDED to
## a lit surface and so had to be dark. A halo is drawn over the sky instead,
## so the hue is kept and the brightness is not.
func glow_colour(id: String) -> Color:
	var data := definition(id)
	var hex := String(data.get("emission", ""))
	if not hex.is_valid_html_color():
		return Color(0.0, 0.0, 0.0, 0.0)
	var lit := Color(hex)
	lit.v = 1.0
	lit.a = clampf(float(data.get("emission_energy", 0.0)) * 2.0, 0.0, 1.0)
	return lit


## True when `id` is at least as good as Granite at everything - which would
## make it a free upgrade rather than a choice. validate.gd fails on any.
func is_strictly_better_than_granite(id: String) -> bool:
	var granite := definition("granite")
	var data := definition(id)
	if granite.is_empty() or data.is_empty() or id == "granite":
		return false
	return float(data["mass"]) <= float(granite["mass"]) \
		and float(data["friction"]) >= float(granite["friction"]) \
		and float(data["grit_mult"]) >= float(granite["grit_mult"]) \
		and float(data["slip_mult"]) <= float(granite["slip_mult"])
