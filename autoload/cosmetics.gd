extends Node
## Cosmetics, bought with Stardust. Autoloaded as "Cosmetics", after GameState.
##
## NOT ONE OF THESE TOUCHES A STAT, and that is a design constraint rather than
## an oversight. Stardust comes from caches hidden along the path; if cosmetics
## carried any power at all, hunting caches would stop being optional and
## become homework. validate.gd fails the build if a cosmetic ever grows a
## field that looks like a stat.
##
## Cosmetics survive a prestige. Taking away the gloves somebody spent
## twenty-eight Stardust on would be indefensible.

const DATA_PATH := "res://data/cosmetics.json"

## Fields a cosmetic may never have. Checked at load AND by validate.gd,
## because the cheapest way for this rule to rot is for someone to add
## "grit_mult": 1.05 to a hat.
const FORBIDDEN_FIELDS: Array[String] = [
	"grit_mult", "push_force_mult", "stamina_max", "slip_resistance",
	"mult", "bonus", "effect", "effects", "stat", "stats",
]

var slots: Array[Dictionary] = []
var items: Array[Dictionary] = []

var _by_id: Dictionary = {}
var _by_slot: Dictionary = {}
var _owned: Dictionary = {}  # id -> true
var _equipped: Dictionary = {}  # slot id -> item id
var _load_errors: Array[String] = []


func _ready() -> void:
	_load_data()
	_ensure_defaults()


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

	for raw: Variant in root.get("slots", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var slot: Dictionary = raw
		slots.append(slot)
		_by_slot[String(slot.get("id", ""))] = [] as Array[Dictionary]

	for raw: Variant in root.get("items", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var id := String(item.get("id", ""))
		if id.is_empty():
			_fail("cosmetic with no id")
			continue
		if _by_id.has(id):
			_fail("duplicate cosmetic id '%s'" % id)
			continue
		var slot_id := String(item.get("slot", ""))
		if not _by_slot.has(slot_id):
			_fail("cosmetic '%s' names unknown slot '%s'" % [id, slot_id])
			continue

		for forbidden: String in FORBIDDEN_FIELDS:
			if item.has(forbidden):
				_fail("cosmetic '%s' has a stat-like field '%s' - cosmetics "
					% [id, forbidden] + "must never affect play")

		item["name"] = String(item.get("name", id))
		item["desc"] = String(item.get("desc", ""))
		item["cost"] = maxi(0, int(item.get("cost", 0)))

		items.append(item)
		_by_id[id] = item
		var bucket: Array[Dictionary] = _by_slot[slot_id]
		bucket.append(item)


func _fail(message: String) -> void:
	_load_errors.append(message)
	push_error("Cosmetics: %s" % message)


func load_errors() -> Array[String]:
	return _load_errors.duplicate()


## The free item in each slot is owned from the start and equipped if nothing
## else is, so the arms are never left with no material at all.
func _ensure_defaults() -> void:
	for slot: Dictionary in slots:
		var slot_id := String(slot["id"])
		var default_id := default_for_slot(slot_id)
		if default_id.is_empty():
			continue
		_owned[default_id] = true
		if not _equipped.has(slot_id) or not _owned.has(String(_equipped[slot_id])):
			_equipped[slot_id] = default_id


func default_for_slot(slot_id: String) -> String:
	for item: Dictionary in in_slot(slot_id):
		if int(item["cost"]) == 0:
			return String(item["id"])
	var bucket := in_slot(slot_id)
	return String(bucket[0]["id"]) if not bucket.is_empty() else ""


# ------------------------------------------------------------------- queries

func count() -> int:
	return items.size()


func definition(id: String) -> Dictionary:
	return _by_id.get(id, {})


func in_slot(slot_id: String) -> Array[Dictionary]:
	return _by_slot.get(slot_id, [] as Array[Dictionary])


func is_owned(id: String) -> bool:
	return _owned.has(id)


## How many cosmetics are owned, not counting the free defaults - otherwise
## the "spend Stardust on something" achievement would be earned at boot.
func owned_count() -> int:
	var total := 0
	for id: String in _owned:
		if int(definition(id).get("cost", 0)) > 0:
			total += 1
	return total


func equipped_in(slot_id: String) -> String:
	return String(_equipped.get(slot_id, default_for_slot(slot_id)))


func is_equipped(id: String) -> bool:
	var item := definition(id)
	if item.is_empty():
		return false
	return equipped_in(String(item["slot"])) == id


func cost_of(id: String) -> int:
	return int(definition(id).get("cost", 0))


func can_buy(id: String) -> bool:
	if is_owned(id) or not _by_id.has(id):
		return false
	return GameState.stardust >= cost_of(id)


# ----------------------------------------------------------- buying, wearing

func buy(id: String) -> bool:
	if not can_buy(id):
		return false
	if not GameState.spend_stardust(cost_of(id)):
		return false
	_owned[id] = true
	# Buying something for the look of it and then not wearing it would be
	# daft, so it goes on straight away.
	equip(id)
	return true


func equip(id: String) -> bool:
	if not is_owned(id):
		return false
	var item := definition(id)
	if item.is_empty():
		return false
	var slot_id := String(item["slot"])
	_equipped[slot_id] = id
	EventBus.cosmetic_equipped.emit(slot_id, id)
	return true


# ------------------------------------------------------------- applied values

## Slot -> item id, shown instead of what he has on. Only the Looks page sets
## it, and only while it draws its own picture of him.
var trying: Dictionary = {}


func _worn(slot_id: String) -> Dictionary:
	return definition(String(trying.get(slot_id, equipped_in(slot_id))))


## Skin and glove colours. The climber tints his glove layer with the second;
## an empty one means bare hands.
func arm_colours() -> Dictionary:
	var item := _worn("gloves")
	var skin := Color(0.78, 0.56, 0.44)
	var glove := Color(0, 0, 0, 0)

	var skin_hex := String(item.get("skin", ""))
	if skin_hex.is_valid_html_color():
		skin = Color(skin_hex)
	var glove_hex := String(item.get("glove", ""))
	if glove_hex.is_valid_html_color():
		glove = Color(glove_hex)

	return { "skin": skin, "glove": glove, "gloved": glove.a > 0.0 }


## What he is dressed in. "rainbow" goes round all of them.
func outfit_colour() -> Color:
	var hex := String(_worn("outfit").get("colour", ""))
	if hex == "rainbow":
		return Color.from_hsv(
			fposmod(Time.get_ticks_msec() * 0.00009, 1.0), 0.52, 1.0)
	return Color(hex) if hex.is_valid_html_color() else Color(0.66, 0.46, 1.0)


## Which picture on the hat sheet, or -1 for a bare head.
func hat_picture() -> int:
	return int(_worn("hat").get("picture", -1))


## The cape's colour and its lining's, or nothing at all.
func cape_colours() -> Array[Color]:
	var item := _worn("cape")
	var hex := String(item.get("colour", ""))
	if not hex.is_valid_html_color():
		return []
	return [Color(hex), Color(String(item.get("lining", hex)))]


## Colour for the boulder's dust trail.
func trail_colour() -> Color:
	var item := _worn("trail")
	var hex := String(item.get("colour", ""))
	if hex.is_valid_html_color():
		return Color(hex)
	return Color(0.60, 0.56, 0.48)


# ------------------------------------------------------------- save / load

func to_dict() -> Dictionary:
	return { "owned": _owned.keys(), "equipped": _equipped }


func from_dict(data: Dictionary) -> void:
	_owned.clear()
	_equipped.clear()

	var owned: Variant = data.get("owned", [])
	if typeof(owned) == TYPE_ARRAY:
		for entry: Variant in (owned as Array):
			var id := String(entry)
			if _by_id.has(id):  # removed since the save was written
				_owned[id] = true

	var equipped: Variant = data.get("equipped", {})
	if typeof(equipped) == TYPE_DICTIONARY:
		for key: Variant in (equipped as Dictionary):
			var slot_id := String(key)
			var id := String((equipped as Dictionary)[key])
			if _by_slot.has(slot_id) and _by_id.has(id):
				_equipped[slot_id] = id

	_ensure_defaults()


## For "New Game" and for tests. Cosmetics are not reset by prestige.
func reset_all() -> void:
	_owned.clear()
	_equipped.clear()
	_ensure_defaults()
