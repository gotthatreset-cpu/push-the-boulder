class_name PowerBar
extends Control
## The hero powers he has won, as a row of round buttons over the upgrade row.
##
## Nothing at all until the first one. Each button is its own clock: grey and
## refilling like a pie while it recharges, with the seconds on it, and bright
## with a ring when it is ready.
##
## Touches are read here directly rather than through Button, because Godot only
## turns the FIRST finger into clicks, and the first finger is usually already
## down, holding for a harder shove.

signal bar_height_changed(height: float)

const ICONS: Texture2D = preload("res://assets/powers/icons.png")
const ICON_TILE := Vector2(192.0, 192.0)
const GAP := 9.0
const BIGGEST := 78.0

var _shown: Array[Dictionary] = []
var _size: float = 64.0
var _lift: float = 0.0
var _hover: int = -1
## id -> how much longer its button is popping, after being won or recharged.
var _pops: Dictionary = {}


func _ready() -> void:
	name = "PowerBar"
	add_to_group("power_bar")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().size_changed.connect(layout)
	EventBus.power_unlocked.connect(_on_unlocked)
	EventBus.power_ready.connect(_on_ready_again)
	EventBus.save_loaded.connect(_on_save_loaded)
	layout()


func _exit_tree() -> void:
	if EventBus.power_unlocked.is_connected(_on_unlocked):
		EventBus.power_unlocked.disconnect(_on_unlocked)
	if EventBus.power_ready.is_connected(_on_ready_again):
		EventBus.power_ready.disconnect(_on_ready_again)
	if EventBus.save_loaded.is_connected(_on_save_loaded):
		EventBus.save_loaded.disconnect(_on_save_loaded)


func _on_unlocked(id: String) -> void:
	_pops[id] = 1.0
	layout()


func _on_ready_again(id: String) -> void:
	_pops[id] = 1.0


func _on_save_loaded(_was_backup: bool) -> void:
	layout()


## How far the row stands up from the upgrade cards. Nothing while it is empty.
func current_height() -> float:
	return 0.0 if _shown.is_empty() else _size + GAP * 2.0


## `lift` is the height of the upgrade row underneath.
func set_lift(lift: float) -> void:
	_lift = lift
	layout()


func layout() -> void:
	var was := current_height()
	_shown = HeroPowers.owned(GameState.powers_unlocked)
	# Room for all six from the start, so winning one never shrinks the rest.
	var room := (get_viewport_rect().size.x - 20.0) / HeroPowers.POWERS.size() - GAP
	var wanted := BIGGEST if Platform.touch or Platform.is_portrait() else 60.0
	_size = clampf(minf(room, wanted), 40.0, BIGGEST)
	if not is_equal_approx(was, current_height()):
		bar_height_changed.emit(current_height())
	queue_redraw()


func button_count() -> int:
	return _shown.size()


func button_size() -> float:
	return _size


## Where button `index` is: its middle.
func middle_of(index: int) -> Vector2:
	var view := get_viewport_rect().size
	var across := _shown.size() * (_size + GAP) - GAP
	return Vector2(
		view.x * 0.5 - across * 0.5 + index * (_size + GAP) + _size * 0.5,
		view.y - _lift - GAP - _size * 0.5)


func _button_at(point: Vector2) -> int:
	for i in _shown.size():
		if point.distance_to(middle_of(i)) <= _size * 0.5 + GAP * 0.4:
			return i
	return -1


func _process(delta: float) -> void:
	visible = not GameState.at_summit
	for id: Variant in _pops.keys():
		_pops[id] = float(_pops[id]) - delta * 2.0
		if float(_pops[id]) <= 0.0:
			_pops.erase(id)
	if not _shown.is_empty():
		queue_redraw()


func _input(event: InputEvent) -> void:
	if _shown.is_empty() or not visible \
			or GameState.ui_blocking or GameState.cutscene:
		return
	if event is InputEventMouseMotion:
		_hover = _button_at((event as InputEventMouseMotion).position)
		return
	var index := -1
	var key := event as InputEventKey
	var touch := event as InputEventScreenTouch
	var click := event as InputEventMouseButton
	if key != null:
		if key.pressed and not key.echo:
			index = int(key.physical_keycode) - KEY_1
	elif touch != null:
		if touch.pressed:
			index = _button_at(touch.position)
	elif click != null:
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			index = _button_at(click.position)
	if index < 0 or index >= _shown.size():
		return
	# Taken even when it is not ready, so a hopeful tap is not a shove as well.
	get_viewport().set_input_as_handled()
	use(index)


func use(index: int) -> bool:
	var powers := get_tree().get_first_node_in_group("hero_powers") as HeroPowers
	if powers == null or index < 0 or index >= _shown.size():
		return false
	return powers.use(String(_shown[index]["id"]))


func _draw() -> void:
	for i in _shown.size():
		_draw_button(i)
	if _hover >= 0 and _hover < _shown.size() and not Platform.touch:
		_tell(_hover)


func _draw_button(i: int) -> void:
	var power := _shown[i]
	var id := String(power["id"])
	var colour: Color = power["colour"]
	var left := GameState.power_cooldown_left(id)
	var is_ready := left <= 0.0
	var pop := clampf(float(_pops.get(id, 0.0)), 0.0, 1.0)
	var middle := middle_of(i)
	var r := _size * 0.5 * (1.0 + 0.22 * sin(pop * PI))
	if is_ready:
		# A slow breath of light round one that is waiting to be used.
		var breath := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004 + i)
		draw_circle(middle, r * (1.08 + 0.05 * breath),
			Color(colour.lightened(0.2), 0.22 + 0.20 * breath + 0.4 * pop),
			true, -1.0, true)
	draw_circle(middle + Vector2(0.0, r * 0.06), r, Color(0.0, 0.0, 0.0, 0.45),
		true, -1.0, true)
	draw_circle(middle, r, colour.darkened(0.45 if is_ready else 0.74),
		true, -1.0, true)
	draw_circle(middle - Vector2(0.0, r * 0.08), r * 0.84,
		colour.darkened(0.22 if is_ready else 0.66), true, -1.0, true)
	var half := r * 0.74
	draw_texture_rect_region(
		ICONS, Rect2(middle - Vector2.ONE * half, Vector2.ONE * half * 2.0),
		Rect2(Vector2(HeroPowers.POWERS.find(power) * ICON_TILE.x, 0.0), ICON_TILE),
		Color.WHITE if is_ready else Color(0.55, 0.55, 0.60, 0.75))
	if is_ready:
		draw_arc(middle, r, 0.0, TAU, 48, colour.lightened(0.35), _size * 0.045, true)
	else:
		var share := clampf(left / float(power["cooldown"]), 0.0, 1.0)
		_pie(middle, r * 0.98, share, Color(0.02, 0.02, 0.05, 0.58))
		draw_arc(middle, r, -PI * 0.5 + TAU * share, PI * 1.5, 48, colour,
			_size * 0.045, true)
		_centred(str(ceili(left)), middle, roundi(_size * 0.34))
	if not Platform.touch:
		var corner := middle + Vector2(r, r) * 0.70
		draw_circle(corner, 10.0, Color(0.08, 0.09, 0.12, 0.95), true, -1.0, true)
		_centred(str(i + 1), corner, 13)


func _centred(text: String, at: Vector2, size: int) -> void:
	var font := get_theme_default_font()
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var from := at + Vector2(-wide * 0.5, size * 0.36)
	draw_string_outline(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		maxi(size / 5, 3), Color(0.0, 0.0, 0.0, 0.8))
	draw_string(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)


func _pie(middle: Vector2, r: float, share: float, colour: Color) -> void:
	if share <= 0.01:
		return
	if share > 0.99:
		draw_circle(middle, r, colour)
		return
	var points := PackedVector2Array([middle])
	var steps := maxi(ceili(share * 40.0), 2)
	for k in steps + 1:
		points.append(
			middle + Vector2.from_angle(-PI * 0.5 + TAU * share * k / steps) * r)
	draw_colored_polygon(points, colour)


## What it does, over the button the mouse is on.
func _tell(index: int) -> void:
	var font := get_theme_default_font()
	var power := _shown[index]
	var accent := (power["colour"] as Color).lightened(0.4)
	var lines: Array[String] = [
		String(power["name"]), String(power["blurb"]),
		"About %s up. Ready again after %d seconds." % [
			Num.format_height(HeroPowers.gain_of(power, GameState.best_height)),
			int(power["cooldown"])],
	]
	var wide := 0.0
	for k in lines.size():
		wide = maxf(wide, font.get_string_size(
			lines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 16 if k == 0 else 13).x)
	var box := Rect2(
		middle_of(index) - Vector2(wide * 0.5 + 12.0, _size * 0.5 + 84.0),
		Vector2(wide + 24.0, 72.0))
	box.position.x = clampf(
		box.position.x, 8.0, maxf(get_viewport_rect().size.x - box.size.x - 8.0, 8.0))
	draw_rect(box, Color(0.05, 0.06, 0.09, 0.95))
	draw_rect(box, power["colour"], false, 1.0)
	for k in lines.size():
		draw_string(
			font, box.position + Vector2(12.0, 22.0 + k * 19.0), lines[k],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16 if k == 0 else 13,
			accent if k == 0 else Color(0.82, 0.85, 0.90))
