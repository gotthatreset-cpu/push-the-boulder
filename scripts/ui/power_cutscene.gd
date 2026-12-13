class_name PowerCutscene
extends CanvasLayer
## Two seconds of comic book: he winds up, he hits it, the word goes up.
##
## The pictures of him are Blender renders (tools/blender/make_powers.py), one
## sheet a power, loaded when it is used and let go of afterwards: a sheet is a
## whole screenful of memory and only one is ever needed. The boulder is the
## one he is really pushing, drawn from its own sheet.

signal finished

## What make_powers.py poses against, in metres from his feet.
const TILE := Vector2(800.0, 552.0)
const TILE_METRES := Vector2(4.8, 3.312)
const ORIGIN_X := 1.4
const FRAMES := 16
const COLUMNS := 4
const ROCK := Vector2(3.05, 1.35)
const ROCK_RADIUS := 1.35
const BEAM_FROM := Vector2(0.92, 1.31)
## Ground shown under his feet.
const FLOOR := 0.42

## What it sounds like: winding up, then landing. Name, volume, pitch.
const WIND_UP: Dictionary = {
	"punch": [["power_charge", 0.7, 1.0], ["grunt_hard", 0.8, 1.0]],
	"dash": [["power_charge", 0.6, 1.5], ["power_whoosh", 0.7, 1.4]],
	"web": [["power_web", 0.8, 1.0], ["power_charge", 0.6, 0.8]],
	"hammer": [["power_charge", 0.7, 0.7], ["thunder", 0.9, 1.2]],
	"giant": [["power_charge", 0.8, 0.5], ["grunt_hard", 1.0, 0.55]],
	"beam": [["power_charge", 0.8, 1.3]],
}
const LANDS: Dictionary = {
	"punch": [["impact_hard", 1.0, 0.9], ["power_boom", 0.9, 1.2]],
	"dash": [["power_whoosh", 1.0, 1.1], ["impact_hard", 0.8, 1.1]],
	"web": [["power_whoosh", 0.9, 0.9], ["impact_hard", 1.0, 1.0]],
	"hammer": [["thunder", 1.0, 0.8], ["power_boom", 1.0, 0.9]],
	"giant": [["impact_hard", 1.0, 0.6], ["power_boom", 1.0, 0.7]],
	"beam": [["power_beam", 1.0, 1.0], ["power_boom", 0.7, 1.3]],
}

var power: Dictionary = {}
var boulder: Boulder2D

var _clock: float = 0.0
var _done: bool = false
var _landed: bool = false
var _stage: Control
var _sheet: Texture2D


func _ready() -> void:
	layer = 6  # over the shop, which cannot be open, and the touch buttons
	name = "PowerCutscene"
	_sheet = load(sheet_path(String(power["id"]))) as Texture2D
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# It has the screen: nothing behind it can be pressed.
	_stage.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage.draw.connect(_paint)
	add_child(_stage)
	_sound(WIND_UP)


static func sheet_path(id: String) -> String:
	return "res://assets/powers/%s.png" % id


func _process(delta: float) -> void:
	# A slow frame - loading the sheet is one - does not skip the wind-up.
	_clock += minf(delta, 0.05)
	_stage.queue_redraw()
	if not _landed and progress() >= float(power["hit"]):
		_landed = true
		_sound(LANDS)
	if _clock >= HeroPowers.CUTSCENE_SECONDS and not _done:
		_done = true
		finished.emit()
		queue_free()


func _sound(from: Dictionary) -> void:
	for one: Array in from[power["id"]]:
		AudioManager.play(String(one[0]), float(one[1]), float(one[2]))


## How far through, 0 to 1.
func progress() -> float:
	return clampf(_clock / HeroPowers.CUTSCENE_SECONDS, 0.0, 1.0)


## The strip of screen the action is in: all of it, or a wide band across the
## middle of an upright phone.
static func panel(view: Vector2) -> Rect2:
	var high := minf(view.y, view.x * 1.02)
	return Rect2(0.0, (view.y - high) * 0.44, view.x, high)


func _paint() -> void:
	var t := progress()
	var hit := float(power["hit"])
	var since := (t - hit) * HeroPowers.CUTSCENE_SECONDS
	var colour: Color = power["colour"]
	var view := _stage.size
	# Slams open at the start and shut at the end.
	var open := minf(smoothstep(0.0, 0.07, t), 1.0 - smoothstep(0.95, 1.0, t))
	var full := panel(view)
	var box := Rect2(
		full.position.x, full.get_center().y - full.size.y * 0.5 * open,
		full.size.x, full.size.y * open
	)
	if box.size.y < 24.0:
		return

	# --- the camera, in metres: on him while he winds up, back at the blow ---
	var scale_ := full.size.y / (TILE_METRES.y + FLOOR)
	var wide := full.size.x / scale_
	var pull := smoothstep(hit - 0.10, hit + 0.04, t)
	# Closer on him at first, unless what he is doing needs the headroom.
	var close := 0.0 if power["id"] in ["hammer", "giant"] else 1.0
	scale_ *= lerpf(1.0 + close * (0.16 + 0.14 * smoothstep(0.0, hit, t)), 1.0, pull)
	var centre_x := lerpf(0.55, 1.75, pull) if wide > 4.4 else lerpf(0.35, 1.55, pull)
	var shake := Vector2.ZERO
	if since > 0.0:
		shake = Vector2(sin(_clock * 91.0), cos(_clock * 77.0)) \
			* exp(-since * 5.0) * full.size.y * 0.03
	var ground := full.end.y - FLOOR * scale_
	var middle := full.get_center().x
	var place := func(x: float, z: float) -> Vector2:
		return Vector2(middle + (x - centre_x) * scale_, ground - z * scale_) + shake

	# --- behind him: a sunburst, then everything streaming past ---
	_stage.draw_rect(box, colour.darkened(0.62))
	var blow: Vector2 = place.call(ROCK.x - ROCK_RADIUS, ROCK.y)
	if since < 0.0:
		_sunburst(box, place.call(0.4, 1.2), colour.darkened(0.44), _clock * 0.5)
	else:
		_sunburst(box, blow, colour.darkened(0.20), _clock * 1.8)
	_halftone(box, colour)
	_speed_lines(box, colour, 1.0 if since > 0.0 else 0.35 + t)

	# --- the hill ---
	var top := clampf(
		(place.call(0.0, 0.0) as Vector2).y, box.position.y, box.end.y)
	_stage.draw_rect(
		Rect2(box.position.x, top, box.size.x, box.end.y - top),
		Color(0.06, 0.05, 0.08))
	_stage.draw_rect(
		Rect2(box.position.x, top, box.size.x, maxf(scale_ * 0.03, 2.0)),
		colour.lightened(0.2))

	# --- the boulder, until it is gone ---
	var flown := maxf(since, 0.0)
	var rock := ROCK + Vector2(
		flown * 1.1 + flown * flown * 5.5, float(power["loft"]) * flown * 0.55)
	if power["id"] == "dash":
		rock = ROCK + Vector2(flown * 1.0 + flown * flown * 0.9, 0.0)
	var squash := 1.0 - 0.10 * exp(-flown * 14.0) if since > 0.0 else 1.0
	_rock(place.call(rock.x, rock.y), ROCK_RADIUS * scale_, flown * 7.0, squash)

	if power["id"] == "beam" and t > hit - 0.05 and t < 0.92:
		var face: Vector2 = place.call(rock.x - ROCK_RADIUS * 0.94, 0.0)
		_beam(place.call(BEAM_FROM.x, BEAM_FROM.y), minf(box.end.x, face.x), scale_)
	if since > 0.0 and since < 0.42:
		_starburst(blow, scale_ * (0.5 + since * 2.6), 1.0 - since / 0.42, colour)

	# --- him ---
	if _sheet != null:
		var frame := clampi(floori(t * FRAMES), 0, FRAMES - 1)
		_stage.draw_texture_rect_region(
			_sheet,
			Rect2(place.call(-ORIGIN_X, TILE_METRES.y), TILE_METRES * scale_),
			Rect2(Vector2(frame % COLUMNS, frame / COLUMNS) * TILE, TILE))

	_bars(view, box, colour)
	_title(full, t, colour)
	if since > 0.0:
		_word(box, since, colour)
		if since < 0.14:
			_stage.draw_rect(box, Color(1.0, 1.0, 1.0, 0.7 * (1.0 - since / 0.14)))


## Wedges of light. They may overrun the panel: the edges are painted over them.
func _sunburst(box: Rect2, at: Vector2, colour: Color, turn: float) -> void:
	var reach := box.size.length() * 1.3
	for k in 14:
		var a := turn + k * TAU / 14.0
		_stage.draw_colored_polygon(PackedVector2Array([
			at, at + Vector2.from_angle(a) * reach,
			at + Vector2.from_angle(a + TAU / 28.0) * reach,
		]), colour)


func _speed_lines(box: Rect2, colour: Color, strength: float) -> void:
	for k in 26:
		var one := fposmod(sin(k * 12.9898) * 43758.5453, 1.0)
		var row := fposmod(sin(k * 78.233) * 12543.137, 1.0)
		var long := box.size.x * (0.12 + 0.30 * one)
		var x := box.end.x - fposmod(
			_clock * box.size.x * (1.6 + 2.2 * one) + one * 9000.0,
			box.size.x + long)
		_stage.draw_rect(
			Rect2(x, box.position.y + row * box.size.y, long,
				box.size.y * 0.0035 * (1.0 + 2.0 * one)),
			Color(colour.lightened(0.65), 0.34 * strength))


## Printer's dots, thickest in the top corner.
func _halftone(box: Rect2, colour: Color) -> void:
	var gap := box.size.y / 22.0
	for row in 8:
		for column in 16:
			var fade := 1.0 - (row + column * 0.5) / 12.0
			if fade > 0.0:
				_stage.draw_circle(
					Vector2(box.end.x - (column + 0.5 * (row % 2)) * gap,
						box.position.y + (row + 0.5) * gap),
					gap * 0.34 * fade, Color(colour.lightened(0.3), 0.40))


func _rock(at: Vector2, radius: float, spin: float, squash: float) -> void:
	var sheet: Texture2D = Boulder2D.ROLL_SHEET
	var tint := Color.WHITE
	var turned := spin
	if boulder != null:
		sheet = boulder.sheet()
		tint = boulder.sheet_tint()
		turned += boulder.spin
	var frame := wrapi(
		roundi(turned / TAU * Boulder2D.SHEET_FRAMES), 0, Boulder2D.SHEET_FRAMES)
	var half := Vector2(squash, 1.0) * radius * Boulder2D.SPRITE_SPAN
	_stage.draw_texture_rect_region(
		sheet, Rect2(at - half, half * 2.0),
		Rect2(Vector2(
			frame % Boulder2D.SHEET_COLUMNS, frame / Boulder2D.SHEET_COLUMNS
		) * Boulder2D.SHEET_TILE, Vector2.ONE * Boulder2D.SHEET_TILE), tint)


func _beam(from: Vector2, right: float, scale_: float) -> void:
	var throb := 1.0 + 0.12 * sin(_clock * 70.0)
	for layer_: Array in [
		[0.40, Color(0.25, 0.70, 1.0, 0.35)], [0.27, Color(0.45, 0.88, 1.0, 0.75)],
		[0.14, Color.WHITE],
	]:
		var thick := float(layer_[0]) * scale_ * throb
		_stage.draw_rect(
			Rect2(from.x, from.y - thick * 0.5, maxf(right - from.x, 0.0), thick),
			layer_[1])


func _starburst(at: Vector2, radius: float, alpha: float, colour: Color) -> void:
	for inner in 2:
		var points := PackedVector2Array()
		for k in 24:
			var long := (1.0 if k % 2 == 0 else 0.56) \
				* (0.86 + 0.28 * fposmod(sin(k * 7.13) * 437.5, 1.0))
			points.append(at + Vector2.from_angle(k * TAU / 24.0 + 0.1)
				* radius * long * (0.66 if inner == 1 else 1.0))
		_stage.draw_colored_polygon(points, Color(
			Color(1.0, 0.98, 0.86) if inner == 1 else colour.lightened(0.35), alpha))


## Dark edges above and below the action, with a line of the power's colour.
func _bars(view: Vector2, box: Rect2, colour: Color) -> void:
	var dark := Color(0.02, 0.02, 0.05)
	_stage.draw_rect(Rect2(0.0, 0.0, view.x, box.position.y), dark)
	_stage.draw_rect(
		Rect2(0.0, box.end.y, view.x, maxf(view.y - box.end.y, 0.0)), dark)
	var line := maxf(box.size.y * 0.010, 3.0)
	_stage.draw_rect(Rect2(0.0, box.position.y, view.x, line), colour)
	_stage.draw_rect(Rect2(0.0, box.end.y - line, view.x, line), colour)


## The name, sliding in from the left on a slanted strip. Along the bottom: some
## of them need all the room there is overhead.
func _title(box: Rect2, t: float, colour: Color) -> void:
	var font := _stage.get_theme_default_font()
	var size := roundi(minf(box.size.y * 0.078, box.size.x * 0.080))
	var title := String(power["name"]).to_upper()
	var long := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var slide := smoothstep(0.04, 0.16, t) * (1.0 - smoothstep(0.90, 0.96, t))
	var left := lerpf(-long - size * 3.0, box.position.x + size * 0.6, slide)
	var y := box.end.y - size * 0.80
	_stage.draw_colored_polygon(PackedVector2Array([
		Vector2(left - size * 4.0, y - size * 1.15),
		Vector2(left + long + size * 1.5, y - size * 1.15),
		Vector2(left + long + size * 0.5, y + size * 0.42),
		Vector2(left - size * 4.0, y + size * 0.42),
	]), Color(0.02, 0.02, 0.05, 0.88))
	_stage.draw_string(
		font, Vector2(left, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		colour.lightened(0.35))


## The word, when it lands.
func _word(box: Rect2, since: float, colour: Color) -> void:
	var font := _stage.get_theme_default_font()
	var word := String(power["word"])
	var size := roundi(minf(box.size.y * 0.20, box.size.x * 0.92 / word.length()))
	var width := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	# It lands big and settles, but never so big that a letter leaves the panel.
	var half := width * 0.5 + size * 0.40
	var grown := minf(1.0 + 0.9 * exp(-since * 16.0), box.size.x * 0.49 / half)
	var middle := Vector2(
		minf(box.position.x + box.size.x * 0.60, box.end.x - half * grown),
		box.position.y + box.size.y * 0.25)
	_stage.draw_set_transform(middle, deg_to_rad(-9.0), Vector2.ONE * grown)
	var at := Vector2(-width * 0.5, size * 0.35)
	for edge: Array in [[0.34, Color(0.04, 0.03, 0.08)], [0.14, colour]]:
		_stage.draw_string_outline(
			font, at, word, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
			roundi(size * float(edge[0])), edge[1])
	_stage.draw_string(
		font, at, word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1.0, 0.96, 0.72))
	_stage.draw_set_transform(Vector2.ZERO)
