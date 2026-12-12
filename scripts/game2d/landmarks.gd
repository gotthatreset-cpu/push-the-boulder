class_name Landmarks
extends Node2D
## The camps, and what is waiting at the top.
##
## A camp is where a run can begin, so it has to be a place and not only a row
## in the shop. The boulder starts beside its fire.

const PROPS: Texture2D = HelperCrew.PROPS
const CAMP := 0
const SUMMIT := 1
## Metres up-hill of the boulder's starting place, so it is in view at once.
const CAMP_AHEAD := 5.2
## Where the fire is inside the camp's tile, in metres from its foot.
const FIRE := Vector2(0.62, -0.30)

var slope: Slope
## Set by the world each frame.
var focus_distance: float = 0.0
## First flat ground at the top, once the hill is built that far.
var crest: float = INF

var _near: Array[float] = []
var _checked_at: float = -INF
var _clock: float = 0.0
var _glow: GradientTexture2D


func _ready() -> void:
	_glow = GradientTexture2D.new()
	_glow.width = 64
	_glow.height = 64
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.5)
	_glow.fill_to = Vector2(1.0, 0.5)
	_glow.gradient = Gradient.new()
	_glow.gradient.set_color(0, Color(1.0, 0.72, 0.34, 1.0))
	_glow.gradient.set_color(1, Color(1.0, 0.5, 0.2, 0.0))


func _process(delta: float) -> void:
	if slope == null:
		return
	_clock += delta
	if absf(focus_distance - _checked_at) > 4.0:
		_look_around()
		queue_redraw()
	elif not _near.is_empty():
		queue_redraw()  # the fire


## Which landmarks are close enough to draw. By height, because asking the hill
## how far away a camp a kilometre up is would build the whole kilometre.
func _look_around() -> void:
	_checked_at = focus_distance
	_near.clear()
	crest = INF
	var height := slope.height_at_distance(focus_distance)
	for i in CampManager.count():
		var altitude := CampManager.altitude_of(i)
		if absf(altitude - height) > 30.0:
			continue
		var start := 12.0 if i == 0 else slope.distance_at_height(altitude)
		_near.append(start + CAMP_AHEAD)
	if height > ZoneManager.summit_height - 30.0:
		crest = find_crest(slope)


## Where the climbing stops: the first flat piece of hill.
static func find_crest(hill: Slope) -> float:
	var at := hill.distance_at_height(ZoneManager.summit_height)
	for _i in 12:
		if hill.incline_at_distance(at) < 0.01:
			break
		at += 1.0
	return at


func _draw() -> void:
	if slope == null:
		return
	for at: float in _near:
		var foot := Slope.to_pixels(slope.point_at_distance(at)) + Vector2(0.0, 4.0)
		var turn := -slope.incline_at_distance(at)
		HelperCrew._prop(self, CAMP, foot, turn)
		var flicker := 0.85 + 0.15 * sin(_clock * 9.0) * sin(_clock * 13.7)
		var reach := 1.5 * Slope.PIXELS_PER_METRE * flicker
		var fire := foot + (FIRE * Slope.PIXELS_PER_METRE).rotated(turn)
		draw_texture_rect(
			_glow, Rect2(fire - Vector2.ONE * reach, Vector2.ONE * reach * 2.0),
			false, Color(1.0, 1.0, 1.0, 0.42 * flicker)
		)
	if crest < INF:
		var foot := Slope.to_pixels(
			slope.point_at_distance(crest + 4.4)) + Vector2(0.0, 4.0)
		HelperCrew._prop(self, SUMMIT, foot, 0.0)
