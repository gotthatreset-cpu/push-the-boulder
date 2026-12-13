class_name HelperCrew
extends Node2D
## The helpers you have hired, at work.
##
## The shop has always said each one "is visible on the mountain". They were,
## in three dimensions; the 2D port kept their push and dropped their bodies.
##
##   goat, villagers   up-hill of the rock, on ropes. More of them as you level.
##   pulley            bolted to the hill ahead; the next one takes over when
##                     the rock gets there, so it is never seen to slide.
##   arm               on a cart behind him, over his head.
##   rockets           on the rock's axle, which does not turn.
##
## Purely a picture. Pusher applies the force.

# --- tools/blender/make_props.py prints these
const WALKERS: Texture2D = preload("res://assets/sprites/helpers.png")
const WALKER_TILE := Vector2(192.0, 192.0)
const WALKER_METRES := 1.9
const PROPS: Texture2D = preload("res://assets/sprites/props.png")
const PROP_TILE := Vector2(512.0, 320.0)
const PROP_METRES := 3.84
const PULLEY := 2
const ARM := 3
const ROCKET := 4

const ROPE := Color(0.70, 0.58, 0.36)
## Metres of ground one walk cycle covers.
const GOAT_STRIDE := 0.64
const VILLAGER_STRIDE := 1.08
const PULLEY_EVERY := 14.0
## Where the rope touches them, in metres from the feet: the ring on a goat's
## collar; a villager's shoulder and then his fist.
const GOAT_KNOTS: Array[Vector2] = [Vector2(0.105, -0.90)]
const VILLAGER_KNOTS: Array[Vector2] = [Vector2(0.11, -1.24), Vector2(0.36, -1.12)]
const GOAT_BOB := 0.018
const VILLAGER_BOB := 0.02
const ROPE_TAIL := Vector2(0.05, 0.24)

var slope: Slope
var boulder: Boulder2D
## Drawn over the rock, for the rockets. Everything else is behind it.
var front: Node2D

var _levels: Dictionary = {}
var _flame: float = 0.0


func setup(new_slope: Slope, new_boulder: Boulder2D) -> void:
	slope = new_slope
	boulder = new_boulder
	front = Node2D.new()
	front.name = "Rockets"
	front.draw.connect(_draw_front)
	EventBus.stats_recomputed.connect(_count)
	_count()


func _exit_tree() -> void:
	if EventBus.stats_recomputed.is_connected(_count):
		EventBus.stats_recomputed.disconnect(_count)


## Read the levels when something is bought, not sixty times a second.
func _count() -> void:
	for up: Dictionary in UpgradeManager.upgrades_in_tree("helpers"):
		_levels[String(up.get("helper", ""))] = \
			UpgradeManager.level_of(String(up["id"]))


func level(helper: String) -> int:
	return int(_levels.get(helper, 0))


## Who is on the ropes, nearest the rock first.
func walkers() -> Array[String]:
	var line: Array[String] = []
	if level("goat") > 0:
		line.append("goat")
	if level("goat") >= 6:
		line.append("goat")
	if level("villagers") > 0:
		for _i in 1 + (level("villagers") - 1) / 4:
			line.append("villager")
	return line


func _process(delta: float) -> void:
	if boulder == null:
		return
	visible = not GameState.at_summit or boulder.velocity >= 0.0
	_flame += delta
	if not walkers().is_empty() or level("pulley") > 0 or level("arm") > 0:
		queue_redraw()
	if level("rockets") > 0:
		front.position = boulder.position
		front.queue_redraw()


func _draw() -> void:
	if slope == null or boulder == null:
		return
	var here := boulder.distance
	var axle := boulder.position

	if level("pulley") > 0:
		var at := ceilf((here + boulder.radius + 3.0) / PULLEY_EVERY) * PULLEY_EVERY
		var foot := _foot(at)
		var tip := foot + Vector2(0.0, -1.42 * Slope.PIXELS_PER_METRE)
		draw_line(axle, tip, ROPE, 2.5, true)
		_prop(self, PULLEY, foot, 0.0)

	if level("arm") > 0:
		# The pad is 1.40 m from the middle of its tile.
		var at := maxf(here - boulder.radius - 1.36, 0.0)
		_prop(self, ARM, _foot(at), -slope.incline_at_distance(at))

	_draw_rope_team()


## Everyone on the rope, nearest the rock first: where his feet are, how he
## leans, which picture he is in, and where the rope touches him.
func rope_team() -> Array[Dictionary]:
	var team: Array[Dictionary] = []
	var next := boulder.distance + boulder.radius + 0.35
	for who: String in walkers():
		var goat := who == "goat"
		next += 0.75 if goat else 0.55
		var lean := -slope.incline_at_distance(next) if goat else 0.0
		var foot := _foot(next)
		var stride := GOAT_STRIDE if goat else VILLAGER_STRIDE
		var frame := wrapi(floori(next / stride * 8.0), 0, 8)
		# They rise and fall twice a cycle, and the knots go with them.
		var bob := (GOAT_BOB if goat else VILLAGER_BOB) * cos(frame * TAU / 4.0)
		var knots := PackedVector2Array()
		for knot: Vector2 in (GOAT_KNOTS if goat else VILLAGER_KNOTS):
			knots.append(foot + ((knot - Vector2(0.0, bob))
				* Slope.PIXELS_PER_METRE).rotated(lean))
		team.append({
			"goat": goat, "at": next, "foot": foot, "lean": lean, "frame": frame,
			"knots": knots,
		})
		next += 0.75 if goat else 0.55
	return team


## ONE rope, from the rock through everybody to the last pair of hands. Each
## of them used to have his own, with more of it painted on the villager, and
## the pieces did not meet.
func _draw_rope_team() -> void:
	var team := rope_team()
	if team.is_empty():
		return
	var rope := PackedVector2Array([boulder.position])
	for one: Dictionary in team:
		rope.append_array(one["knots"])
	if not bool(team.back()["goat"]):
		# What is left over hangs out of the last one's fist.
		rope.append(rope[rope.size() - 1] + ROPE_TAIL * Slope.PIXELS_PER_METRE)
	_rope(rope)

	var side := WALKER_METRES * Slope.PIXELS_PER_METRE
	for one: Dictionary in team:
		draw_set_transform(one["foot"], one["lean"])
		draw_texture_rect_region(
			WALKERS, Rect2(-side * 0.5, -side, side, side),
			SpriteTint.tile_rect(
				one["frame"], 0 if one["goat"] else 1, WALKER_TILE)
		)
	draw_set_transform(Vector2.ZERO)

	# It passes behind a goat, but over a villager's near shoulder and arm.
	var at := 1
	for one: Dictionary in team:
		var knots: PackedVector2Array = one["knots"]
		if not one["goat"]:
			var from := rope[at - 1]
			var back := knots[0] + (from - knots[0]).limit_length(
				0.30 * Slope.PIXELS_PER_METRE)
			var over := PackedVector2Array([back])
			over.append_array(knots)
			if one == team.back():
				over.append(rope[rope.size() - 1])
			_rope(over)
		at += knots.size()


func _rope(points: PackedVector2Array) -> void:
	draw_polyline(points, ROPE, 2.5, true)


func _foot(distance: float) -> Vector2:
	return Slope.to_pixels(slope.point_at_distance(distance)) + Vector2(0.0, 3.0)


static func _prop(on: CanvasItem, tile: int, foot: Vector2, turn: float) -> void:
	var size := Vector2(PROP_METRES, PROP_METRES * PROP_TILE.y / PROP_TILE.x) \
		* Slope.PIXELS_PER_METRE
	on.draw_set_transform(foot, turn)
	on.draw_texture_rect_region(
		PROPS, Rect2(Vector2(-size.x * 0.5, -size.y), size),
		Rect2(Vector2(tile * PROP_TILE.x, 0.0), PROP_TILE)
	)
	on.draw_set_transform(Vector2.ZERO)


func _draw_front() -> void:
	if level("rockets") <= 0 or boulder == null:
		return
	var turn := -slope.incline_at_distance(boulder.distance)
	var m := Slope.PIXELS_PER_METRE
	var at := Vector2(0.10, -0.30).rotated(turn) * m
	if GameState.run_active:
		front.draw_set_transform(at, turn)
		for k in 2:
			var flicker := 0.34 + 0.10 * sin(_flame * (31.0 + k * 9.0))
			var wide := 0.15 - 0.06 * k
			var long := flicker * (1.0 - 0.45 * k)
			front.draw_colored_polygon(PackedVector2Array([
				Vector2(-0.78, -wide) * m, Vector2(-0.78, wide) * m,
				Vector2(-0.78 - long, 0.0) * m,
			]), Color(1.0, 0.55, 0.16) if k == 0 else Color(1.0, 0.88, 0.45))
	# The rocket sits in the middle of its tile rather than on the bottom.
	var half := PROP_METRES * PROP_TILE.y / PROP_TILE.x * 0.5 * m
	_prop(front, ROCKET, at + Vector2(0.0, half).rotated(turn), turn)
