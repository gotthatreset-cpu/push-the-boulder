class_name HeroPowers
extends Node2D
## Hero powers: one tap, a two-second cutscene, and the boulder goes flying.
##
## Each is given for reaching a height for the first time and kept for good,
## through the bottom of the mountain and through becoming a Legend. After that
## it costs nothing but waiting: the cooldown runs whenever the game does,
## whether or not there is a climb on.
##
## The boulder is CARRIED while a power has it, from where it was to where the
## power puts it, rather than pushed. A shove in newtons big enough to feel like
## a superhero at 30 m would do nothing at 3000.

## In order of height, which is also the order of the buttons, the keys 1 to 6
## and the pictures on icons.png.
##   gain    metres of height: so many, plus this share of the best height
##   loft    metres the boulder leaves the ground by, at the top of its flight
##   steady  carried along at one speed, rather than struck and slowing
##   fresh   seconds afterwards in which pushing does not tire him
##   hit     how far through the cutscene the blow lands
const POWERS: Array[Dictionary] = [
	{"id": "punch", "name": "Flying Punch", "unlock": 25.0, "cooldown": 90.0,
		"gain": Vector2(4.0, 0.007), "loft": 1.6, "steady": false, "fresh": 0.0,
		"hit": 0.62, "word": "POW!", "colour": Color("#e8463a"),
		"blurb": "One flying punch, and the boulder sails up the hill."},
	{"id": "dash", "name": "Lightning Dash", "unlock": 100.0, "cooldown": 140.0,
		"gain": Vector2(5.0, 0.009), "loft": 0.0, "steady": true, "fresh": 0.0,
		"hit": 0.56, "word": "ZOOM!", "colour": Color("#f7b92a"),
		"blurb": "He runs so fast that the boulder has to keep up."},
	{"id": "web", "name": "Web Slingshot", "unlock": 250.0, "cooldown": 200.0,
		"gain": Vector2(6.0, 0.011), "loft": 2.6, "steady": false, "fresh": 0.0,
		"hit": 0.63, "word": "THWIP!", "colour": Color("#2fb8ae"),
		"blurb": "Two strands of web, one very long stretch, and let go."},
	{"id": "hammer", "name": "Thunder Hammer", "unlock": 550.0, "cooldown": 270.0,
		"gain": Vector2(8.0, 0.009), "loft": 1.2, "steady": false, "fresh": 8.0,
		"hit": 0.64, "word": "KRAKOOM!", "colour": Color("#5b8cf0"),
		"blurb": "Calls down lightning. He does not tire for 8 seconds after."},
	{"id": "giant", "name": "Giant Smash", "unlock": 1000.0, "cooldown": 360.0,
		"gain": Vector2(10.0, 0.017), "loft": 3.2, "steady": false, "fresh": 0.0,
		"hit": 0.64, "word": "SMASH!", "colour": Color("#62bb4a"),
		"blurb": "He gets big, green and cross. The furthest throw of all."},
	{"id": "beam", "name": "Power Beam", "unlock": 1700.0, "cooldown": 480.0,
		"gain": Vector2(12.0, 0.015), "loft": 0.5, "steady": true, "fresh": 5.0,
		"hit": 0.60, "word": "VOOOM!", "colour": Color("#46c8f5"),
		"blurb": "Light from both hands. He does not tire for 5 seconds after."},
]
## No power carries him further than this, however high he has been.
const MOST_GAIN := 60.0
const CUTSCENE_SECONDS := 2.0
## Metres a second the boulder is carried at on average, and the shortest and
## longest it can take.
const CARRY_SPEED := 42.0
const CARRY_SECONDS := Vector2(1.0, 4.0)
const STREAK_SECONDS := 0.45

## The simulator turns these off: they are two seconds of nothing happening.
var cutscenes: bool = true

var boulder: Boulder2D
var slope: Slope
var pusher: Pusher

var _carrying: Dictionary = {}
var _from: float = 0.0
var _to: float = 0.0
var _clock: float = 0.0
var _length: float = 1.0
var _streaks: Array[Dictionary] = []
var _streak_colour := Color.WHITE


func setup(new_slope: Slope, new_boulder: Boulder2D, new_pusher: Pusher) -> void:
	slope = new_slope
	boulder = new_boulder
	pusher = new_pusher


func _ready() -> void:
	add_to_group("hero_powers")
	EventBus.height_changed.connect(_on_height_changed)
	_grant()


func _exit_tree() -> void:
	# Leaving for the menu mid-cutscene must not leave the next game frozen.
	GameState.cutscene = false
	if EventBus.height_changed.is_connected(_on_height_changed):
		EventBus.height_changed.disconnect(_on_height_changed)


static func find(id: String) -> Dictionary:
	for power: Dictionary in POWERS:
		if power["id"] == id:
			return power
	return {}


## The ones `unlocked` names, in order.
static func owned(unlocked: Array[String]) -> Array[Dictionary]:
	var mine: Array[Dictionary] = []
	for power: Dictionary in POWERS:
		if unlocked.has(String(power["id"])):
			mine.append(power)
	return mine


## How many metres of height `power` is worth to someone who has been this high.
static func gain_of(power: Dictionary, best_height: float) -> float:
	var gain: Vector2 = power["gain"]
	return minf(gain.x + gain.y * best_height, MOST_GAIN)


func _on_height_changed(_height: float) -> void:
	_grant()


## Hand over whatever his best height has earned. An old save that has already
## been higher gets them all at once.
func _grant() -> void:
	if GameState.powers_unlocked.size() >= POWERS.size():
		return
	for power: Dictionary in POWERS:
		var id := String(power["id"])
		if GameState.best_height < float(power["unlock"]):
			return
		if not GameState.powers_unlocked.has(id):
			GameState.powers_unlocked.append(id)
			EventBus.power_unlocked.emit(id)


func _process(delta: float) -> void:
	tick(delta)
	for one: Dictionary in _streaks:
		one["age"] = float(one["age"]) + delta
	if not _streaks.is_empty():
		while not _streaks.is_empty() \
				and float(_streaks[0]["age"]) > STREAK_SECONDS:
			_streaks.pop_front()
		queue_redraw()


## Time passing. Not during a cutscene.
func tick(delta: float) -> void:
	if GameState.cutscene:
		return
	for id: Variant in GameState.power_cooldowns.keys():
		var left := float(GameState.power_cooldowns[id]) - delta
		if left > 0.0:
			GameState.power_cooldowns[id] = left
		else:
			GameState.power_cooldowns.erase(id)
			EventBus.power_ready.emit(String(id))


func can_use(id: String) -> bool:
	return GameState.powers_unlocked.has(id) \
		and GameState.power_cooldown_left(id) <= 0.0 \
		and GameState.run_active and not GameState.cutscene \
		and not GameState.ui_blocking and not is_carrying() \
		and not pusher.is_exhausted()


## Returns whether anything happened.
func use(id: String) -> bool:
	if not can_use(id):
		return false
	var power := find(id)
	GameState.power_cooldowns[id] = float(power["cooldown"])
	GameState.bump("powers_used")
	if not cutscenes:
		EventBus.power_used.emit(id)
		_strike(power)
		return true
	GameState.cutscene = true
	var scene := PowerCutscene.new()
	scene.power = power
	scene.boulder = boulder
	scene.finished.connect(_on_cutscene_finished.bind(power))
	add_child(scene)
	EventBus.power_used.emit(id)
	return true


func _on_cutscene_finished(power: Dictionary) -> void:
	GameState.cutscene = false
	if GameState.run_active:
		_strike(power)


func _strike(power: Dictionary) -> void:
	_carrying = power
	_streak_colour = power["colour"]
	_from = boulder.distance
	var here := slope.height_at_distance(_from)
	_to = maxf(
		slope.distance_at_height(here + gain_of(power, GameState.best_height)),
		_from + 1.0
	)
	_clock = 0.0
	_length = clampf(
		(_to - _from) / CARRY_SPEED, CARRY_SECONDS.x, CARRY_SECONDS.y)
	boulder.unstoppable = true
	EventBus.camera_shake_requested.emit(0.8)
	EventBus.screen_flash_requested.emit(Color(power["colour"], 0.45), 0.5)
	EventBus.power_struck.emit(String(power["id"]), boulder.position)


func is_carrying() -> bool:
	return not _carrying.is_empty()


## Called by the world in place of the push while a power has the boulder.
func carry(delta: float) -> void:
	_clock += delta
	var t := clampf(_clock / _length, 0.0, 1.0)
	# Struck, it leaves fast and slows; carried, it holds one speed.
	var share := t if bool(_carrying["steady"]) else 1.0 - (1.0 - t) * (1.0 - t)
	boulder.carry_to(
		lerpf(_from, _to, share), delta, float(_carrying["loft"]) * sin(t * PI))
	_streaks.append({"at": boulder.position, "age": 0.0})
	if t >= 1.0:
		_land()


func _land() -> void:
	pusher.fresh_for = maxf(pusher.fresh_for, float(_carrying["fresh"]))
	if float(_carrying["loft"]) > 0.0:
		EventBus.boulder_impact.emit(4.0, boulder.position)
		EventBus.camera_shake_requested.emit(0.35)
	boulder.unstoppable = false
	# Still rolling at whatever he can keep up with, not stopped dead.
	boulder.velocity = minf(maxf(boulder.velocity, 1.0), pusher.walking_pace())
	_carrying = {}


## A new climb: whatever was in the air no longer is.
func reset() -> void:
	_carrying = {}
	_streaks.clear()
	if boulder != null:
		boulder.unstoppable = false
	queue_redraw()


## A comet's tail behind the boulder, in the power's colour.
func _draw() -> void:
	if _streaks.size() < 2 or boulder == null:
		return
	var points := PackedVector2Array()
	var shades := PackedColorArray()
	var corners := PackedInt32Array()
	for i in _streaks.size():
		var here: Vector2 = _streaks[i]["at"]
		var other: Vector2 = _streaks[i - 1]["at"] if i > 0 else _streaks[1]["at"]
		var along := here - other
		if along.length_squared() < 0.001:
			along = Vector2.RIGHT
		elif i == 0:
			along = -along
		var left := clampf(1.0 - float(_streaks[i]["age"]) / STREAK_SECONDS, 0.0, 1.0)
		var side := along.normalized().orthogonal() \
			* boulder.radius * Slope.PIXELS_PER_METRE * 0.92 * left
		var shade := Color(_streak_colour.lightened(0.25), 0.62 * left)
		points.append_array([here + side, here - side])
		shades.append_array([shade, shade])
		if i > 0:
			var at := i * 2
			corners.append_array([at - 2, at - 1, at, at, at - 1, at + 1])
	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), corners, points, shades)
