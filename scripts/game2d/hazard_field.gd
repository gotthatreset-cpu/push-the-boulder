class_name HazardField
extends Node2D
## What is lying on the hill: mud, ice, loose rocks and Stardust caches.
##
## DETERMINISTIC BY SEGMENT. Segment 480 has the same hazards every time the
## game is played, on any machine, because the only randomness is a
## RandomNumberGenerator seeded from `world_seed` and the segment index. That
## is what makes a run repeatable, what lets a collected cache stay collected,
## and what the determinism test asserts.
##
## In three dimensions this was spread across the terrain streamer, which
## built hazards into each chunk as it loaded, freed them as it unloaded, and
## needed a `collected_caches` set to stop caches being re-collectable every
## time you walked away and came back. Here the hazards for a span are simply
## computed from the span, so there is nothing to free and nothing to go
## stale - but the collected set stays, because it is still the thing that
## stops a cache paying twice.

## Change to reshuffle every hazard on the mountain.
@export var world_seed: int = 12345
## Metres either side of the boulder kept live.
@export var span: float = 90.0
## A loose rock lets go when the boulder gets this close below it, in metres.
## About three seconds of warning.
@export var rock_trigger: float = 14.0

var slope: Slope = null

## Patches currently applied to the rock, so enter/exit stay balanced.
var _active_surfaces: Dictionary = {}
## Live nodes, keyed by segment index.
var _rocks: Dictionary = {}
var _caches: Dictionary = {}
var _known: Dictionary = {}
var _known_seed: int = 0

## A patch of mud or ice: a stretch of the hill, not an object.
class Patch:
	var kind: String = "mud"
	var from: float = 0.0
	var to: float = 0.0

	func _init(new_kind: String, new_from: float, new_to: float) -> void:
		kind = new_kind
		from = new_from
		to = new_to

	func contains(distance: float) -> bool:
		return distance >= from and distance <= to


func setup(new_slope: Slope) -> void:
	slope = new_slope
	_known.clear()


## Every hazard on one segment. Pure: same inputs, same output, no side
## effects, which is what makes it testable without building a world.
##
## Remembered, because update() asks for about thirty of them sixty times a
## second and seeding a generator for each was most of its cost.
func hazards_for_segment(index: int) -> Array[Dictionary]:
	if _known_seed != world_seed:
		_known.clear()
		_known_seed = world_seed
	if not _known.has(index):
		if _known.size() > 512:
			_known.clear()
		_known[index] = _roll_segment(index)
	return _known[index]


func _roll_segment(index: int) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if slope == null or index < 0:
		return found
	var start := float(index) * slope.segment_length
	var height := slope.height_at_distance(start)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d" % [world_seed, index])

	# These names come from data/zones.json, so they must match it exactly -
	# the loose rock is "rolling_rock" there, not "rock".
	for kind: String in ZoneManager.hazard_names():
		var chance := ZoneManager.hazard_chance(height, kind)
		if chance <= 0.0:
			continue
		if rng.randf() >= chance:
			continue
		match kind:
			"mud", "ice":
				var length := rng.randf_range(2.5, 6.0)
				var at := start + rng.randf_range(0.0, slope.segment_length - 1.0)
				found.append({
					"kind": kind, "from": at, "to": at + length,
				})
			"rolling_rock":
				found.append({
					"kind": "rolling_rock",
					"at": start + rng.randf_range(1.0, slope.segment_length - 1.0),
					"radius": rng.randf_range(0.28, 0.55),
				})
			"cache":
				found.append({
					"kind": "cache",
					"at": start + rng.randf_range(1.0, slope.segment_length - 1.0),
					"amount": 1 + rng.randi_range(0, 2),
					"id": index,
				})
	return found


## Every patch of mud or ice overlapping a stretch of hill, for drawing.
func patches_between(from: float, to: float) -> Array[Patch]:
	var found: Array[Patch] = []
	if slope == null:
		return found
	# A patch can run on past its own segment, so start one early.
	var first := maxi(int(from / slope.segment_length) - 1, 0)
	for index in range(first, int(to / slope.segment_length) + 1):
		for h: Dictionary in hazards_for_segment(index):
			var kind := String(h["kind"])
			if kind == "mud" or kind == "ice":
				found.append(Patch.new(kind, float(h["from"]), float(h["to"])))
	return found


## A signature of one segment's hazards, for the determinism test.
func signature_for_segment(index: int) -> String:
	var parts: Array[String] = []
	for h: Dictionary in hazards_for_segment(index):
		match String(h["kind"]):
			"rolling_rock":
				parts.append("rock:%.3f:%.2f" % [h["radius"], h["at"]])
			"cache":
				parts.append("cache:%d:%.2f" % [h["amount"], h["at"]])
			_:
				parts.append("patch:%s:%.2f" % [h["kind"], h["from"]])
	parts.sort()
	return "|".join(parts)


## Which surface the hill has at `distance`, from the patches overlapping it.
func surface_at(distance: float) -> String:
	if slope == null:
		return "rock"
	var best := "rock"
	var best_priority := -1
	var centre := int(distance / maxf(slope.segment_length, 0.001))
	# A patch can run past the end of its own segment, so look one back.
	for index in range(maxi(centre - 1, 0), centre + 2):
		for h: Dictionary in hazards_for_segment(index):
			var kind := String(h["kind"])
			if kind != "mud" and kind != "ice":
				continue
			if distance < float(h["from"]) or distance > float(h["to"]):
				continue
			var priority := int(
				Boulder2D.SURFACES.get(kind, {}).get("priority", 0)
			)
			if priority > best_priority:
				best_priority = priority
				best = kind
	return best


## Keep the live hazards in step with where the rock is, and apply whatever
## surface it is standing on.
func update(boulder: Boulder2D) -> void:
	if slope == null or boulder == null:
		return

	# --- surface under the rock ---
	var wanted := surface_at(boulder.distance)
	for kind: String in ["mud", "ice"]:
		var should := wanted == kind
		var active := bool(_active_surfaces.get(kind, false))
		if should and not active:
			boulder.enter_surface(kind)
			GameState.bump(kind + "_crossed")
			_active_surfaces[kind] = true
		elif active and not should:
			boulder.exit_surface(kind)
			_active_surfaces[kind] = false

	# --- spawn and retire objects across the live span ---
	var first := maxi(int((boulder.distance - span) / slope.segment_length), 0)
	var last := int((boulder.distance + span) / slope.segment_length)
	for index in range(first, last + 1):
		_ensure_segment(index)

	_retire(_rocks, first, last)
	_retire(_caches, first, last)

	for node: Variant in _caches.values():
		# Valid BEFORE cast: a collected cache or a spent rock has freed itself,
		# and casting a freed object is an error in its own right.
		if is_instance_valid(node):
			var cache := node as StardustCache2D
			cache.check(boulder.distance, boulder.radius)
	for node: Variant in _rocks.values():
		if is_instance_valid(node):
			var rock := node as RollingRock2D
			var above := rock.distance - boulder.distance
			if not rock.released and above > 0.0 and above < rock_trigger:
				rock.release()
			rock.check(boulder)


func _ensure_segment(index: int) -> void:
	for h: Dictionary in hazards_for_segment(index):
		match String(h["kind"]):
			"rolling_rock":
				if _rocks.has(index):
					continue
				var rock := RollingRock2D.make(
					float(h["at"]), float(h["radius"])
				)
				add_child(rock)
				rock.place(slope)
				_rocks[index] = rock
			"cache":
				if _caches.has(index):
					continue
				var cache := StardustCache2D.make(
					int(h["id"]), int(h["amount"])
				)
				add_child(cache)
				cache.place(slope, float(h["at"]))
				_caches[index] = cache


func _retire(store: Dictionary, first: int, last: int) -> void:
	for index: Variant in store.keys():
		var i := int(index)
		if i >= first and i <= last:
			continue
		var node: Variant = store[index]
		if is_instance_valid(node):
			(node as Node).queue_free()
		store.erase(index)


## Drop every live hazard, for a fresh run.
func clear_all() -> void:
	for store: Dictionary in [_rocks, _caches]:
		for node: Variant in store.values():
			if is_instance_valid(node):
				(node as Node).queue_free()
		store.clear()
	_active_surfaces.clear()
