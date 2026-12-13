class_name CastShadows
extends Node2D
## A soft shadow on the ground under everyone who stands on it.
##
## The hill is cut open towards us, so there is no ground in front of them for
## a shadow to fall on: it lies on the skin of the hill and fades down into it.
## That is the lower half of a round smudge, with its flat edge on the surface.

## How far into the hill it reaches, in metres.
const DEEP := 0.34

var slope: Slope
var boulder: Boulder2D
var climber: Climber
var crew: HelperCrew

var _smudge: GradientTexture2D


func setup(
	new_slope: Slope, new_boulder: Boulder2D, new_climber: Climber,
	new_crew: HelperCrew
) -> void:
	slope = new_slope
	boulder = new_boulder
	climber = new_climber
	crew = new_crew
	_smudge = GradientTexture2D.new()
	_smudge.width = 64
	_smudge.height = 64
	_smudge.fill = GradientTexture2D.FILL_RADIAL
	_smudge.fill_from = Vector2(0.5, 0.5)
	_smudge.fill_to = Vector2(1.0, 0.5)
	_smudge.gradient = Gradient.new()
	_smudge.gradient.set_color(0, Color(0.0, 0.0, 0.0, 1.0))
	_smudge.gradient.set_color(1, Color(0.0, 0.0, 0.0, 0.0))


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if slope == null or boulder == null:
		return
	# Down-hill of the light, which is up and to the left.
	_under(boulder.distance + boulder.radius * 0.12, boulder.radius * 1.15, 0.62, 1.5)
	if climber.visible:
		_under(climber.distance, 0.55, 0.40)
	if crew.visible:
		for one: Dictionary in crew.rope_team():
			_under(float(one["at"]), 0.55 if one["goat"] else 0.42, 0.40)


func _under(distance: float, reach: float, dark: float, deeper: float = 1.0) -> void:
	var m := Slope.PIXELS_PER_METRE
	draw_set_transform(
		Slope.to_pixels(slope.point_at_distance(maxf(distance, 0.0))),
		-slope.incline_at_distance(distance)
	)
	draw_texture_rect_region(
		_smudge, Rect2(-reach * m, 0.0, reach * m * 2.0, DEEP * deeper * m),
		Rect2(0.0, 32.0, 64.0, 32.0), Color(1.0, 1.0, 1.0, dark)
	)
	draw_set_transform(Vector2.ZERO)
