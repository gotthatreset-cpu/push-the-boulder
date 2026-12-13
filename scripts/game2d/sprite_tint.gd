class_name SpriteTint
extends RefCounted
## Turns a wanted colour into the modulate that gets it out of a GREY render.
##
## Every Blender sheet in this game - the boulder, the plants, the hillside
## rocks - is rendered neutral grey so that one sheet can serve every boulder
## type and every zone palette. The engine then tints it, and tinting
## MULTIPLIES: granite's 0.46 times the boulder sheet's 0.556 average comes
## out at 0.26, which is nearly black. The first rendered boulder looked like
## a lump of coal for exactly this reason.
##
## So the sheet's own grey has to be divided back out before the wanted colour
## is applied. The cap is the other half of it: dividing by the mean alone
## pushes the sheet's BRIGHTEST pixels past 1.0 and clips the highlights to
## flat white, so the gain is also limited to whatever keeps the peak inside
## range. Dark colours get the full correction, pale ones get less - which is
## right, because a pale rock has less headroom to play with.
##
## The mean and peak are measured, not guessed: tools/blender/pack_sheet.py
## prints them for each sheet it writes, and they change whenever a sheet is
## re-rendered.


## `wanted` is the colour the sheet should end up looking like. `sheet_mean`
## and `sheet_peak` come from pack_sheet.py's output for that sheet.
static func for_colour(wanted: Color, sheet_mean: float, sheet_peak: float) -> Color:
	var brightest := maxf(maxf(wanted.r, wanted.g), wanted.b)
	var gain := 1.0 / maxf(sheet_mean, 0.001)
	if brightest > 0.0:
		gain = minf(gain, 1.0 / maxf(sheet_peak * brightest, 0.001))
	return Color(wanted.r * gain, wanted.g * gain, wanted.b * gain, wanted.a)


## One picture on a sheet, less a hair off its top and sides.
##
## The art stands on the bottom edge of its tile, and the tile above it on the
## sheet does too. Scaled, the two smear together by half a pixel, which drew
## a faint dotted line in the air over every plant from the second row down.
static func tile_rect(column: int, row: int, tile: Vector2) -> Rect2:
	return Rect2(
		column * tile.x + 1.0, row * tile.y + 1.0, tile.x - 2.0, tile.y - 1.0
	)
