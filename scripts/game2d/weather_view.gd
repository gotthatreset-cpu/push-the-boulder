class_name WeatherView
extends Node2D
## Rain and snow, as data/zones.json asks for them.
##
## PURELY SOMETHING TO LOOK AT. The zones that have weather already have wind,
## ice or lightning doing the punishing; see the note in zones.json.
##
## Every drop is worked out from its number and the clock - no particle nodes,
## no state - so it is already falling on the first frame, fills any shape of
## screen, and costs one draw call for rain and one batch for snow.

## Drops on screen at intensity 1 and full detail, per 500 x 900 of screen.
const RAIN_DROPS := 150.0
const SNOW_FLAKES := 230.0
const REFERENCE_AREA := 500.0 * 900.0
## A wide desktop window has three times the area; it does not need it all.
const MOST := 600

const RAIN_COLOUR := Color(0.80, 0.88, 0.96, 0.34)
const SNOW_COLOUR := Color(1.0, 1.0, 1.0, 0.85)
## Seconds to fade from one zone's weather into the next.
const FADE_SECONDS := 2.5
## Extra room round the screen, so nothing is seen appearing at an edge.
const MARGIN := 40.0

## Both set by the world each frame, in screen pixels.
var view_size: Vector2 = Vector2(500, 900)
var camera_at: Vector2 = Vector2.ZERO

## What is being drawn now, and what it is on its way to.
var kind: String = "none"
var intensity: float = 0.0
var _wanted_kind: String = "none"
var _wanted_intensity: float = 0.0
var _clock: float = 0.0
var _flake: GradientTexture2D


func _ready() -> void:
	_flake = GradientTexture2D.new()
	_flake.width = 16
	_flake.height = 16
	_flake.fill = GradientTexture2D.FILL_RADIAL
	_flake.fill_from = Vector2(0.5, 0.5)
	_flake.fill_to = Vector2(1.0, 0.5)
	_flake.gradient = Gradient.new()
	_flake.gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	_flake.gradient.colors = PackedColorArray([
		Color.WHITE, Color(1.0, 1.0, 1.0, 0.8), Color(1.0, 1.0, 1.0, 0.0),
	])


func set_weather(new_kind: String, new_intensity: float) -> void:
	_wanted_kind = new_kind if new_kind in ["rain", "snow"] else "none"
	_wanted_intensity = clampf(new_intensity, 0.0, 1.0)
	if _wanted_kind == "none":
		_wanted_intensity = 0.0


## How many are falling, at this intensity, quality and size of screen.
func drop_count() -> int:
	var full := RAIN_DROPS if kind == "rain" else SNOW_FLAKES
	if kind == "none":
		return 0
	return mini(roundi(
		full * intensity * Settings.detail()
		* view_size.x * view_size.y / REFERENCE_AREA
	), MOST)


func _process(delta: float) -> void:
	# Wrapped, because a float clock loses its small steps over a long session.
	_clock = fmod(_clock + delta, 3600.0)
	# Rain has to stop before it can start snowing.
	var target := _wanted_intensity if kind == _wanted_kind else 0.0
	intensity = move_toward(intensity, target, delta / FADE_SECONDS)
	if is_zero_approx(intensity) and kind != _wanted_kind:
		kind = _wanted_kind
	visible = kind != "none" and intensity > 0.0
	if visible:
		queue_redraw()


func _draw() -> void:
	match kind:
		"rain":
			_draw_rain()
		"snow":
			_draw_snow()


## Where drop `i` is. Moves against the camera by `depth`, so climbing through
## it feels like moving, and wraps round a box a little larger than the screen.
func _place(i: int, fall: Vector2, depth: float) -> Vector2:
	var box := view_size + Vector2.ONE * MARGIN * 2.0
	var at := Vector2(_noise(i, 1), _noise(i, 2)) * box \
		+ fall * _clock - camera_at * depth
	return Vector2(fposmod(at.x, box.x), fposmod(at.y, box.y)) \
		- Vector2.ONE * MARGIN


## A fixed number in 0..1 for drop `i`, different for each `salt`.
static func _noise(i: int, salt: int) -> float:
	return fposmod(sin(float(i) * 12.9898 + float(salt) * 78.233) * 43758.5453, 1.0)


## Each drop is a sliver: nothing at the top, widest and brightest at the end
## it falls towards. They were plain lines, which broke up into rows of dots.
func _draw_rain() -> void:
	var count := drop_count()
	if count < 1:
		return
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	var corners := PackedInt32Array()
	for i in count:
		var near := lerpf(0.55, 1.0, _noise(i, 3))
		var fall := Vector2(-150.0, 900.0) * near
		var at := _place(i, fall, near)
		var end := at + fall * 0.044
		var half := Vector2(1.5 * near, 0.0)
		points.append_array([at, end - half, end + half, end + fall * 0.004])
		var bright := Color(RAIN_COLOUR, 0.62 * near * near)
		colours.append_array([Color(RAIN_COLOUR, 0.0), bright, bright, bright])
		var first := i * 4
		corners.append_array([
			first, first + 1, first + 2, first + 1, first + 3, first + 2
		])
	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), corners, points, colours
	)


func _draw_snow() -> void:
	for i in drop_count():
		var near := lerpf(0.45, 1.0, _noise(i, 3))
		# The harder it snows, the more it is blowing rather than drifting.
		var fall := Vector2(lerpf(-12.0, -320.0, intensity), lerpf(80.0, 190.0, intensity)) * near
		var at := _place(i, fall, near)
		at.x += sin(_clock * (0.7 + near) + float(i)) * 9.0
		var size := lerpf(4.0, 13.0, near * near)
		var colour := SNOW_COLOUR
		colour.a *= near
		draw_texture_rect(
			_flake, Rect2(at - Vector2.ONE * size * 0.5, Vector2.ONE * size),
			false, colour
		)
