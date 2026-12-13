class_name Outfit
extends RefCounted
## What he is wearing, drawn on whatever pose he is in.
##
## Used by the climber on the hill, the one on the menu and the one at the top
## of the Looks page, so that all three are the same person. Everything is in
## metres from the foot on the ground, y up, and `ppm` is how many pixels a
## metre is.
##
## Outfit, gloves: a tint on the climber's own sheets.
## Hat: one picture, laid on the head wherever the pose has put it.
## Cape: drawn here, because it has to blow about.

const HATS: Texture2D = preload("res://assets/sprites/hats.png")
const HAT_TILE := 192.0
const HAT_COLUMNS := 4
const HAT_COUNT := 8
## From tools/blender/make_hats.py: metres a tile covers, and where in it the
## middle of his head is, from the left and from the bottom.
const HAT_METRES := 1.0
const HAT_HEAD := Vector2(0.5, 0.40)

const CAPE_LENGTH := 0.92
const CAPE_ROWS := 7


## Draw all of him. `blend` is 1 for `cycle` alone, and less while he is still
## changing over from `old_cycle`.
static func paint(
	on: CanvasItem, ppm: float, cycle: int, phase: float, flutter: float, blow: float,
	old_cycle: int = -1, old_phase: float = 0.0, blend: float = 1.0
) -> void:
	var changing := old_cycle >= 0 and blend < 1.0
	var neck := neck_at(cycle, phase)
	var head := head_at(cycle, phase)
	if changing:
		neck = neck_at(old_cycle, old_phase).lerp(neck, blend)
		head = head_at(old_cycle, old_phase).lerp(head, blend)

	var cape := Cosmetics.cape_colours()
	if not cape.is_empty():
		_cape(on, ppm, neck, flutter, blow, cape[0], cape[1])
	if changing:
		_body(on, ppm, old_cycle, old_phase, 1.0 - blend)
	_body(on, ppm, cycle, phase, blend if changing else 1.0)
	var hat := Cosmetics.hat_picture()
	if hat >= 0:
		# A nod, with the lean of the neck.
		_hat(on, ppm, head, -(head.x - neck.x - 0.035) * 1.6, hat)


static func frame_of(cycle: int, phase: float) -> int:
	return cycle * Climber.CYCLE_FRAMES + wrapi(
		roundi(phase / TAU * Climber.CYCLE_FRAMES), 0, Climber.CYCLE_FRAMES)


static func _body(
	on: CanvasItem, ppm: float, cycle: int, phase: float, alpha: float
) -> void:
	if alpha <= 0.0:
		return
	var frame := frame_of(cycle, phase)
	var tile := Climber.SHEET_TILE
	var source := Rect2(
		float(frame % Climber.SHEET_COLUMNS) * tile.x,
		float(frame / Climber.SHEET_COLUMNS) * tile.y, tile.x, tile.y)
	# The tile's bottom edge is the ground - the Blender camera's frame
	# starts at z = 0 - so this hangs the tile UP from the origin.
	var place := Rect2(
		-Climber.SHEET_ORIGIN_X * ppm, -Climber.SHEET_METRES.y * ppm,
		Climber.SHEET_METRES.x * ppm, Climber.SHEET_METRES.y * ppm)
	var tint := SpriteTint.for_colour(
		Cosmetics.outfit_colour(), Climber.SHEET_MEAN, Climber.SHEET_PEAK)
	tint.a *= alpha
	on.draw_texture_rect_region(Climber.SHEET, place, source, tint)

	var worn := Cosmetics.arm_colours()
	if bool(worn["gloved"]):
		var glove := SpriteTint.for_colour(
			worn["glove"], Climber.GLOVE_MEAN, Climber.GLOVE_PEAK)
		glove.a *= alpha
		on.draw_texture_rect_region(Climber.GLOVE_SHEET, place, source, glove)


# ---------------------------------------------------------------- where he is

## The shoulders and the head in any frame of the sheet: pose() in
## tools/blender/make_climber.py, which is what the sheet was drawn from.
static func neck_at(cycle: int, phase: float) -> Vector2:
	var effort := _effort_of(cycle)
	var step := _snapped(phase)
	if cycle == Climber.CYCLE_CHEER:
		var beat := sin(step * 2.0)
		return Climber.shoulder_at(Climber.BODY, 0.0) \
			+ Vector2(0.0, maxf(beat, 0.0) * 0.15 - maxf(-beat, 0.0) * 0.09)
	return Climber.shoulder_at(Climber.BODY, effort) \
		+ Vector2(_surge(effort, step), sin(step) * (0.004 + effort * 0.010))


static func head_at(cycle: int, phase: float) -> Vector2:
	var effort := _effort_of(cycle)
	var step := _snapped(phase)
	if cycle == Climber.CYCLE_CHEER:
		return neck_at(cycle, phase) + Vector2(0.035, Climber.BODY * 0.140)
	return neck_at(cycle, phase) + Vector2(
		0.035 + effort * 0.075,
		Climber.BODY * 0.140 + sin(step * 2.0) * 0.012 - _surge(effort, step) * 0.15)


static func _effort_of(cycle: int) -> float:
	return [1.0, 0.14, 0.0, 0.0][cycle]


static func _surge(effort: float, step: float) -> float:
	return maxf(sin(step), 0.0) * 0.035 * effort


## To the nearest frame there is a picture of, or the hat slides on his head.
static func _snapped(phase: float) -> float:
	return roundf(phase / TAU * Climber.CYCLE_FRAMES) * TAU / Climber.CYCLE_FRAMES


# ------------------------------------------------------------------ the pieces

static func _hat(on: CanvasItem, ppm: float, head: Vector2, nod: float, index: int) -> void:
	var source := Rect2(
		(index % HAT_COLUMNS) * HAT_TILE, floorf(index / float(HAT_COLUMNS)) * HAT_TILE,
		HAT_TILE, HAT_TILE)
	var across := HAT_METRES * ppm
	# Turned about the middle of his head. The pieces are put through the turn
	# here because draw_set_transform would undo the caller's own.
	var corners := PackedVector2Array()
	var uvs := PackedVector2Array()
	var sheet := HATS.get_size()
	for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
		var off := (corner - Vector2(HAT_HEAD.x, 1.0 - HAT_HEAD.y)) * across
		corners.append(Vector2(head.x, -head.y) * ppm + off.rotated(-nod))
		uvs.append((source.position + corner * HAT_TILE) / sheet)
	on.draw_polygon(corners, PackedColorArray([Color.WHITE]), uvs, HATS)


## A length of cloth from the back of his neck. `blow` is how hard the air is
## going past, from 0, hanging, to 1, streaming out behind.
static func _cape(
	on: CanvasItem, ppm: float, neck: Vector2, flutter: float, blow: float,
	colour: Color, lining: Color
) -> void:
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	var turns: Array[float] = []
	var at := neck + Vector2(-0.02, 0.045)
	var span := CAPE_LENGTH / CAPE_ROWS
	for row in CAPE_ROWS + 1:
		var down := row / float(CAPE_ROWS)
		# From straight down, swinging out behind him, and rippling more the
		# further it is from his neck.
		var ripple := sin(flutter - down * 4.2) * (0.08 + 0.24 * blow) * down
		var angle := 0.24 + 1.15 * blow * (1.0 - 0.35 * down) + ripple
		var along := Vector2(-sin(angle), -cos(angle))
		var across := Vector2(-along.y, along.x) * -1.0
		var wide := 0.07 + 0.34 * sqrt(down)
		inner.append(Vector2(at.x, -at.y) * ppm)
		var edge := at + across * wide
		outer.append(Vector2(edge.x, -edge.y) * ppm)
		turns.append(ripple)
		at += along * span
	for row in CAPE_ROWS:
		var middle := (inner[row] + outer[row] + inner[row + 1] + outer[row + 1]) * 0.25
		# Facets, as everything else here has: each leans its own way to the light.
		var light := clampf((turns[row + 1] - turns[row]) * 2.0, -0.26, 0.10)
		for face: Array in [
			[inner[row], outer[row], 0.06], [outer[row], outer[row + 1], 0.14],
			[outer[row + 1], inner[row + 1], -0.06], [inner[row + 1], inner[row], -0.20],
		]:
			var shade: float = light + face[2]
			var cloth := colour.lightened(shade) if shade > 0.0 else colour.darkened(-shade)
			on.draw_colored_polygon(
				PackedVector2Array([middle, face[0], face[1]]), cloth)
	# The hem, in the colour of the lining.
	var hem := 0.16
	on.draw_colored_polygon(PackedVector2Array([
		inner[CAPE_ROWS], outer[CAPE_ROWS],
		outer[CAPE_ROWS].lerp(outer[CAPE_ROWS - 1], hem * 2.0),
		inner[CAPE_ROWS].lerp(inner[CAPE_ROWS - 1], hem * 2.0),
	]), lining)
	on.draw_circle(inner[0], 0.045 * ppm, lining)
