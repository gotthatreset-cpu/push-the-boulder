class_name Ceremony
extends CanvasLayer
## The two things worth stopping for: standing on the top, and giving it all up
## to be a Legend.
##
## The summit clears everything else off the screen and lets off fireworks until
## something is chosen. A Legend gets three seconds of gold, over the first few
## steps of the new climb. Neither takes a touch, so neither can be in the way.

const TITLE_SECONDS := 4.2     # the summit's, before SummitPanel opens
const LEGEND_SECONDS := 3.2
const GOLD := Color("#ffce4a")
const FIREWORK_COLOURS: Array[Color] = [
	Color("#ff6a5a"), Color("#ffd24a"), Color("#6fe08a"), Color("#6ab8ff"),
	Color("#d58aff"), Color("#fff3d0"),
]

var _stage: Control
var _summit: float = -1.0      # seconds since, or below 0 for not now
var _legend: float = -1.0
var _count: int = 0
var _points: int = 0
var _rockets: Array[Dictionary] = []
var _next_rocket: float = 0.0
var _fireworks_left: float = 0.0
var _hidden: Array[CanvasLayer] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "Ceremony"
	layer = 7
	# A Legend is also made in the shop, which holds the game still.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.draw.connect(_paint)
	add_child(_stage)
	set_process(false)
	visible = false
	EventBus.summit_reached.connect(_on_summit)
	EventBus.became_legend.connect(_on_legend)
	EventBus.run_started.connect(_on_run_started)


func _exit_tree() -> void:
	for pair: Array in [
		[EventBus.summit_reached, _on_summit], [EventBus.became_legend, _on_legend],
		[EventBus.run_started, _on_run_started],
	]:
		var event: Signal = pair[0]
		if event.is_connected(pair[1]):
			event.disconnect(pair[1])


func _on_summit(_altitude: float) -> void:
	_summit = 0.0
	_next_rocket = 0.7
	_fireworks_left = 45.0
	# Under the panel that asks what next, and over the sky.
	layer = 3
	_show_controls(false)
	_start()


func _on_legend(count: int, points: int) -> void:
	_legend = 0.0
	_count = count
	_points = points
	layer = 7
	_start()


func _on_run_started() -> void:
	_summit = -1.0
	_rockets.clear()
	_fireworks_left = 0.0
	_show_controls(true)


## He is staying up there: the buttons come back.
func leave_him_to_it() -> void:
	_show_controls(true)


## The HUD and the touch buttons, which sit on top of him on a phone.
func _show_controls(shown: bool) -> void:
	if shown:
		for other: CanvasLayer in _hidden:
			if is_instance_valid(other):
				other.visible = true
		_hidden.clear()
		return
	for path: String in ["../HUD", "../TouchControls"]:
		var other := get_node_or_null(path) as CanvasLayer
		# A PC never had the touch buttons on, and must not be given them.
		if other != null and other.visible:
			other.visible = false
			_hidden.append(other)


func is_showing() -> bool:
	return _summit >= 0.0 or _legend >= 0.0


func _start() -> void:
	visible = true
	set_process(true)


func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	if _summit >= 0.0:
		_summit += delta
	if _legend >= 0.0:
		_legend += delta
		if _legend >= LEGEND_SECONDS:
			_legend = -1.0
	_fire_rockets(delta)
	if _summit < 0.0 and _legend < 0.0:
		visible = false
		set_process(false)
	_stage.queue_redraw()


# ------------------------------------------------------------------ fireworks

func _fire_rockets(delta: float) -> void:
	if _summit >= 0.0 and _fireworks_left > 0.0:
		_fireworks_left -= delta
		_next_rocket -= delta
		if _next_rocket <= 0.0:
			_next_rocket = _rng.randf_range(0.35, 0.95)
			var sparks: Array[Vector2] = []
			var count := _rng.randi_range(18, 30)
			for k in count:
				sparks.append(Vector2.from_angle(TAU * k / count + _rng.randf() * 0.12)
					* _rng.randf_range(0.82, 1.0) * (1.0 if k % 3 else 0.55))
			_rockets.append({
				"x": _rng.randf_range(0.10, 0.90), "top": _rng.randf_range(0.12, 0.42),
				"age": 0.0, "size": _rng.randf_range(0.10, 0.19), "sparks": sparks,
				"colour": FIREWORK_COLOURS[_rng.randi() % FIREWORK_COLOURS.size()],
			})
	for i in range(_rockets.size() - 1, -1, -1):
		_rockets[i]["age"] = float(_rockets[i]["age"]) + delta
		if float(_rockets[i]["age"]) > 2.1:
			_rockets.remove_at(i)


const CLIMB := 0.55

func _paint_rocket(rocket: Dictionary) -> void:
	var view := _stage.size
	var age := float(rocket["age"])
	var colour: Color = rocket["colour"]
	var top := Vector2(float(rocket["x"]) * view.x, float(rocket["top"]) * view.y)
	var unit := minf(view.x, view.y)
	if age < CLIMB:
		var t := age / CLIMB
		var at := top + Vector2(0.0, (1.0 - t) * (1.0 - t) * view.y * 0.42)
		_stage.draw_line(at, at + Vector2(0.0, unit * 0.05 * (1.0 - t) + 4.0),
			Color(1.0, 0.9, 0.65, 0.8), unit * 0.004, true)
		return
	var t := (age - CLIMB) / (2.1 - CLIMB)
	var spread := (1.0 - pow(1.0 - t, 3.0)) * unit * float(rocket["size"])
	var fall := Vector2(0.0, t * t * unit * 0.07)
	var fade := (1.0 - t) * (1.0 - t * 0.4)
	if t < 0.18:
		_stage.draw_circle(top, unit * 0.05 * (1.0 - t / 0.18), Color(1.0, 1.0, 0.95, 0.6))
	for spark: Vector2 in rocket["sparks"]:
		var at := top + spark * spread + fall
		_stage.draw_line(top + spark * spread * 0.80 + fall * 0.8, at,
			Color(colour, 0.45 * fade), unit * 0.0035, true)
		_stage.draw_circle(at, unit * 0.0048 * (0.5 + fade), Color(
			colour.lightened(0.35), fade))


# ------------------------------------------------------------------ the words

func _paint() -> void:
	for rocket: Dictionary in _rockets:
		_paint_rocket(rocket)
	var view := _stage.size
	if _summit >= 0.0 and _summit < TITLE_SECONDS + 0.4:
		var seen := smoothstep(0.15, 0.40, _summit) \
			* (1.0 - smoothstep(TITLE_SECONDS, TITLE_SECONDS + 0.4, _summit))
		var middle := Vector2(view.x * 0.5, view.y * 0.27)
		var size := minf(view.x * 0.115, view.y * 0.15)
		_words("THE SUMMIT", middle, size, GOLD, seen, _summit - 0.15)
		_words("%s up, and he pushed it all the way" % Num.format_mark(ZoneManager.summit_height),
			middle + Vector2(0.0, size * 1.0), minf(size * 0.34, view.x * 0.042),
			Color("#f4efe2"), seen * smoothstep(0.7, 1.1, _summit))
	if _legend >= 0.0:
		_paint_legend(view)


func _paint_legend(view: Vector2) -> void:
	var seen := smoothstep(0.0, 0.18, _legend) \
		* (1.0 - smoothstep(LEGEND_SECONDS - 0.55, LEGEND_SECONDS, _legend))
	_stage.draw_rect(Rect2(Vector2.ZERO, view), Color(0.06, 0.04, 0.02, 0.86 * seen))
	var middle := Vector2(view.x * 0.5, view.y * 0.40)
	var reach := view.length()
	for k in 16:
		var a := _legend * 0.22 + k * TAU / 16.0
		_stage.draw_polygon(PackedVector2Array([
			middle, middle + Vector2.from_angle(a) * reach,
			middle + Vector2.from_angle(a + TAU / 32.0) * reach,
		]), PackedColorArray([
			Color(GOLD, 0.42 * seen), Color(GOLD, 0.0), Color(GOLD, 0.0)]))

	var unit := minf(view.x, view.y)
	var laurel := unit * 0.40 * _landing(_legend)
	_stage.draw_texture_rect(
		UpgradeIcons.of("str_myth"),
		Rect2(middle - Vector2(laurel, laurel) * Vector2(0.5, 0.56), Vector2(laurel, laurel)),
		false, Color(1.0, 1.0, 1.0, seen))
	var size := minf(view.x * 0.17, view.y * 0.15)
	var under := middle + Vector2(0.0, unit * 0.20 + size * 0.62)
	_words("LEGEND", under, size, GOLD, seen, _legend - 0.25)
	var small := minf(size * 0.34, view.x * 0.046)
	_words("%s ascent given up for %d point%s" % [
			_ordinal(_count), _points, "" if _points == 1 else "s"],
		under + Vector2(0.0, size * 0.80), small, Color("#f4efe2"),
		seen * smoothstep(0.5, 0.8, _legend))
	_words("Grit x%.2f    Push x%.2f    for good" % [
			GameState.legend_grit_mult, GameState.legend_push_mult],
		under + Vector2(0.0, size * 0.80 + small * 1.55), small, Color("#a9f08f"),
		seen * smoothstep(0.8, 1.1, _legend))


## Arrives too big and settles.
func _landing(since: float) -> float:
	return 1.0 + 0.7 * exp(-maxf(since, 0.0) * 9.0)


static func _ordinal(number: int) -> String:
	var ending := "th"
	if number % 100 < 11 or number % 100 > 13:
		ending = String({1: "st", 2: "nd", 3: "rd"}.get(number % 10, "th"))
	return "%d%s" % [number, ending]


func _words(
	text: String, middle: Vector2, size: float, colour: Color, alpha: float,
	landed: float = 99.0
) -> void:
	if alpha <= 0.0 or landed < 0.0:
		return
	var font := _stage.get_theme_default_font()
	var points := maxi(roundi(size), 8)
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	# Never wider than the screen, however big it lands.
	var grown := minf(_landing(landed), _stage.size.x * 0.94 / wide)
	_stage.draw_set_transform(middle, 0.0, Vector2(grown, grown))
	var at := Vector2(-wide * 0.5, points * 0.35)
	_stage.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points,
		maxi(roundi(points * 0.22), 3), Color(0.07, 0.05, 0.03, 0.9 * alpha))
	_stage.draw_string(
		font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, Color(colour, alpha))
	_stage.draw_set_transform(Vector2.ZERO)
