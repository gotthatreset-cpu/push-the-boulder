class_name Slope
extends Node2D
## The hill, in two dimensions.
##
## This replaces the 3D Mountain, and keeps its geometry maths exactly: the
## path is a chain of fixed-length segments, segment `i` always has the same
## incline every time the game is played, and the incline is scaled by the
## zone you are climbing through. Keeping those numbers identical is what lets
## the 2D game climb at the same rate as the 3D one did, so every pacing test
## carries over unchanged.
##
## WHAT CHANGED is the dimension, not the shape. A 3D Transform3D frame per
## segment becomes a Vector2 point per segment, and the basis - which only
## ever encoded one angle, the incline - becomes that angle on its own.
##
## UNITS ARE METRES. Pixels appear only at the moment of drawing, through
## PIXELS_PER_METRE. Keeping the simulation in metres means stats, pacing and
## the save file never had to learn about a new unit.
##
## THE FRAME INVARIANT, inherited from the 3D version because it caused a real
## bug there: `_points[i]` is the start of segment i, and `_inclines[i]` is
## that same segment's angle. A frame is NOT the end of the previous segment.
## Getting this off by one put a step at every segment boundary and cut the
## first-run peak by three quarters, and nothing but a playtest caught it.

## Metres along the hill per segment.
@export var segment_length: float = 8.0
## Steepness before any zone scaling or undulation.
@export var base_incline_degrees: float = 14.0
## How much the incline wanders segment to segment.
@export var incline_variation_degrees: float = 2.2
## How quickly it wanders. Deliberately irrational-ish so the hill does not
## visibly repeat.
@export var undulation_frequency: float = 0.37
## Hard ceiling on cached segments, so a runaway loop cannot eat memory.
@export var max_segments: int = 20000

## How wide the drawn hill is. Purely cosmetic - the simulation is 1D.
const PIXELS_PER_METRE := 48.0
## Segments generated per growth step.
const SEGMENTS_PER_GROWTH := 64

## Start of segment i, in metres. +x is up-hill, +y is UP (not Godot's screen
## convention - the conversion happens in to_pixels()).
var _points: PackedVector2Array = PackedVector2Array()
## Incline of segment i, in radians.
var _inclines: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	_reset()


func _reset() -> void:
	_points = PackedVector2Array([Vector2.ZERO])
	_inclines = PackedFloat32Array()
	_ensure_segments(SEGMENTS_PER_GROWTH)


## Rebuild from nothing. Used when a run restarts from a different camp.
func refresh_now() -> void:
	_reset()


## Steepness of segment `i`, which starts at `height` metres up.
##
## Zones scale the incline, and the scale is read from the height already
## reached. That is a mild feedback loop, but the hill is strictly monotonic
## in height so it always terminates, and it means the slope steepens as you
## climb into Storm Peaks without a second pass over the whole hill.
func incline_for_segment(i: int, height: float) -> float:
	# The top is flat. Half a metre over the summit line, so the boulder is
	# still climbing when it crosses it.
	if height >= ZoneManager.summit_height + 0.5:
		return 0.0
	var scale := ZoneManager.incline_scale_at_height(height)
	return deg_to_rad(
		(base_incline_degrees
			+ sin(float(i) * undulation_frequency) * incline_variation_degrees)
		* scale
	)


## Grow the cache until it holds at least `up_to` segments.
func _ensure_segments(up_to: int) -> void:
	var target: int = mini(up_to, max_segments)
	while _inclines.size() < target:
		var i := _inclines.size()
		var start := _points[i]
		var incline := incline_for_segment(i, start.y)
		_inclines.append(incline)
		# +x up-hill, +y up. Segment i runs from _points[i] to _points[i + 1].
		_points.append(start + Vector2(
			cos(incline) * segment_length,
			sin(incline) * segment_length
		))


func segment_count() -> int:
	return _inclines.size()


func total_length() -> float:
	return segment_length * float(_inclines.size())


func total_height() -> float:
	if _points.size() < 2:
		return 0.0
	return _points[_points.size() - 1].y - _points[0].y


## Height in metres at `distance` metres along the hill.
func height_at_distance(distance: float) -> float:
	return point_at_distance(distance).y


## The point `distance` metres along the hill, in metres.
func point_at_distance(distance: float) -> Vector2:
	var t := maxf(distance, 0.0) / maxf(segment_length, 0.001)
	_ensure_segments(int(ceil(t)) + 2)
	t = clampf(t, 0.0, float(_points.size() - 1))
	var i := int(floor(t))
	if i >= _points.size() - 1:
		return _points[_points.size() - 1]
	return _points[i].lerp(_points[i + 1], t - float(i))


## Incline in radians `distance` metres along the hill.
func incline_at_distance(distance: float) -> float:
	var t := maxf(distance, 0.0) / maxf(segment_length, 0.001)
	_ensure_segments(int(ceil(t)) + 2)
	var i: int = clampi(int(floor(t)), 0, maxi(_inclines.size() - 1, 0))
	if _inclines.is_empty():
		return deg_to_rad(base_incline_degrees)
	if i >= _inclines.size() - 1:
		return _inclines[_inclines.size() - 1]
	# Smooth across the boundary so the rock does not feel a kink.
	return lerpf(_inclines[i], _inclines[i + 1], t - float(i))


## The unit vector pointing up-hill at `distance`, in metres-space.
func up_hill_at(distance: float) -> Vector2:
	var a := incline_at_distance(distance)
	return Vector2(cos(a), sin(a))


## The outward surface normal at `distance`, in metres-space.
func normal_at(distance: float) -> Vector2:
	var a := incline_at_distance(distance)
	return Vector2(-sin(a), cos(a))


## Which segment sits at `height`. Binary search, valid because the hill is
## strictly monotonic in height.
func segment_at_height(height: float) -> int:
	if _points.size() < 2:
		return 0
	if height <= _points[0].y:
		return 0
	# Nothing is higher than the top, and the flat never gets there.
	height = minf(height, ZoneManager.summit_height)
	while _points[_points.size() - 1].y < height \
			and _inclines.size() < max_segments:
		_ensure_segments(_inclines.size() + SEGMENTS_PER_GROWTH)
	var low := 0
	var high := _points.size() - 1
	while low < high - 1:
		@warning_ignore("integer_division")
		var mid := (low + high) / 2
		if _points[mid].y <= height:
			low = mid
		else:
			high = mid
	return low


## Distance along the hill at `height`. The inverse of the walk above, used by
## CampManager to turn a camp's altitude into a start position.
func distance_at_height(height: float) -> float:
	var segment := segment_at_height(height)
	if segment + 1 >= _points.size():
		return float(segment) * segment_length
	# Interpolate inside the segment so a camp lands exactly on its boundary
	# rather than up to 8 m away from it.
	var low := _points[segment].y
	var high := _points[segment + 1].y
	var t := 0.0 if high <= low else clampf((height - low) / (high - low), 0.0, 1.0)
	return (float(segment) + t) * segment_length


## Metres-space (y up) to Godot 2D pixel-space (y down).
static func to_pixels(metres: Vector2) -> Vector2:
	return Vector2(metres.x * PIXELS_PER_METRE, -metres.y * PIXELS_PER_METRE)
