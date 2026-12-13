class_name UpgradeIcons
extends RefCounted
## Small pictures for the shop and the bottom bar: one to an upgrade, one to a
## boulder, and one for each tab.
##
## The upgrades' come from tools/blender/make_icons.py and the boulders' are
## the first frame of each rolling sheet. tools/validate.gd checks that every
## upgrade and boulder in the data has one.

const SHEET: Texture2D = preload("res://assets/sprites/icons.png")
const TILE := 128.0
const COLUMNS := 8
## In the order make_icons.py draws them.
const ORDER: Array[String] = [
	"str_shoulder", "str_core", "str_legs", "str_topspin", "str_back", "str_wrists",
	"str_grind", "str_deadlift", "str_overdrive", "str_titan", "str_myth",
	"end_lungs", "end_pace", "end_recover", "end_grit_teeth", "end_capacity",
	"end_efficiency", "end_second_wind", "end_marathon", "end_reserves",
	"end_tireless", "end_eternal",
	"grip_chalk", "grip_stance", "grip_reach", "grip_catch", "grip_calluses",
	"grip_anchor", "grip_reflex", "grip_wingspan", "grip_vice", "grip_unshakable",
	"grip_inevitable",
	"gear_boots", "gear_satchel", "gear_gloves", "gear_strides", "gear_cleats",
	"gear_ledger", "gear_harness", "gear_pack", "gear_crampons", "gear_exosuit",
	"gear_vacuum",
	"help_goat", "help_villagers", "help_pulley", "help_arm", "help_rockets",
]

const BOULDERS: Texture2D = preload("res://assets/sprites/boulder_icons.png")
const BOULDER_ORDER: Array[String] = ["granite", "marble", "gold", "crystal", "meteorite"]

## What stands for a whole tab.
const TABS := {
	"strength": "str_deadlift", "endurance": "end_tireless", "grip": "grip_reflex",
	"gear": "gear_boots", "helpers": "help_goat", "@cosmetics": "gear_gloves",
	"@legend": "str_myth", "@achievements": "end_marathon", "@stats": "gear_ledger",
}


## The picture for an upgrade, or null for one without.
static func of(id: String) -> Texture2D:
	var index := ORDER.find(id)
	if index < 0:
		return null
	return _cut(SHEET, Rect2(
		(index % COLUMNS) * TILE, floorf(index / float(COLUMNS)) * TILE, TILE, TILE))


static func of_boulder(id: String) -> Texture2D:
	var index := BOULDER_ORDER.find(id)
	if index < 0:
		return null
	return _cut(BOULDERS, Rect2(index * TILE, 0.0, TILE, TILE))


## `index` is the power's place in HeroPowers.POWERS.
static func of_power(index: int) -> Texture2D:
	return _cut(PowerBar.ICONS, Rect2(
		Vector2(index * PowerBar.ICON_TILE.x, 0.0), PowerBar.ICON_TILE))


static func of_tab(id: String) -> Texture2D:
	match id:
		"@boulders":
			return of_boulder("granite")
		"@powers":
			return of_power(0)
	return of(String(TABS.get(id, "")))


static func _cut(sheet: Texture2D, region: Rect2) -> Texture2D:
	var piece := AtlasTexture.new()
	piece.atlas = sheet
	piece.region = region
	piece.filter_clip = true
	return piece


## A picture on a dark round plate, edged in `accent`, `size` across.
static func plate(picture: Texture2D, accent: Color, size: float) -> PanelContainer:
	var back := PanelContainer.new()
	back.custom_minimum_size = Vector2(size, size)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = accent.darkened(0.74)
	box.border_color = Color(accent, 0.75)
	box.set_border_width_all(2)
	box.set_corner_radius_all(roundi(size * 0.24))
	box.set_content_margin_all(size * 0.10)
	back.add_theme_stylebox_override("panel", box)
	back.add_child(image(picture))
	return back


static func image(picture: Texture2D) -> TextureRect:
	var shown := TextureRect.new()
	shown.texture = picture
	shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	shown.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	shown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return shown
