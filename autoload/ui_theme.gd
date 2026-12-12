extends Node
## The game's look. Autoloaded as "UiTheme", first, so it is in place before
## any Control exists.
##
## Builds one Theme in code and assigns it to the window root, which every
## Control inherits. So the menus, the settings page, the shop and the HUD all
## pick it up without a single one of them knowing it exists - and restyling
## the whole game is editing this file.
##
## THE PALETTE
##
## Weathered stone and old parchment, with a bronze accent: dark slate panels,
## warm off-white text, and a brass-coloured highlight for anything you can
## act on. It is meant to look like gear left out in the weather, which is
## what everything in this game is.
##
## Built in code rather than as a .tres because a theme resource is two
## hundred lines of opaque sub-resources that no one can diff, and because the
## colours below want to be named constants other files can use.

# --- the palette ---
const BACKDROP := Color("#111318")
const PANEL := Color("#1b1f27")
const PANEL_RAISED := Color("#242934")
const BORDER := Color("#3b4252")
const BORDER_BRIGHT := Color("#55607a")

const TEXT := Color("#e9e1ce")
const TEXT_DIM := Color("#8d8676")
const TEXT_FAINT := Color("#5c584f")

## Bronze. Anything you can press, or that just changed.
const ACCENT := Color("#d8a24a")
const ACCENT_DIM := Color("#8e6b31")
const ACCENT_GLOW := Color("#f0c070")

const GOOD := Color("#9fc07a")
const BAD := Color("#c9644a")
const COLD := Color("#7fb3d0")

# --- sizes ---
const FONT_SMALL := 13
const FONT_BODY := 15
const FONT_LABEL := 17
const FONT_HEADING := 21
const FONT_TITLE := 32
const FONT_HUGE := 54

const CORNER := 3

var theme: Theme


func _ready() -> void:
	theme = build()
	# Applied to the window root, so every Control in every scene inherits it,
	# including ones built at runtime like the shop rows.
	get_tree().root.theme = theme
	# And to scenes loaded later - change_scene_to_file replaces the current
	# scene but not the root, so this only needs doing once.
	#
	# EXCEPT through a CanvasLayer. A Control only inherits from a parent that
	# is itself a Control or a Window, and the HUD, shop, pause menu and touch
	# buttons all hang off CanvasLayers inside a Node2D - so they call
	# apply_to() themselves. Without it every in-game button wore Godot's
	# default grey and "Buy" did not look like something you could press.


## Give the theme to every Control directly under a CanvasLayer.
func apply_to(layer: CanvasLayer) -> void:
	for child: Node in layer.get_children():
		if child is Control:
			(child as Control).theme = theme


# ------------------------------------------------------------------- building

func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = FONT_BODY

	_style_buttons(t)
	_style_labels(t)
	_style_panels(t)
	_style_sliders(t)
	_style_toggles(t)
	_style_dropdowns(t)
	_style_scrollbars(t)
	_style_progress(t)
	_style_tooltips(t)
	_style_dialogs(t)

	return t


## Buttons are the main thing the player touches, so they carry the accent:
## a bronze left edge that brightens and thickens on hover, which reads as
## "this one" without the whole control changing colour.
func _style_buttons(t: Theme) -> void:
	var normal := _box(PANEL_RAISED, BORDER)
	normal.border_width_left = 3
	normal.border_color = ACCENT_DIM
	_margins(normal, 16, 8)

	var hover := _box(PANEL_RAISED.lightened(0.10), BORDER_BRIGHT)
	hover.border_width_left = 5
	hover.border_color = ACCENT
	_margins(hover, 16, 8)

	var pressed := _box(ACCENT_DIM.darkened(0.45), ACCENT)
	pressed.border_width_left = 5
	_margins(pressed, 16, 8)

	var disabled := _box(PANEL.darkened(0.15), BORDER.darkened(0.3))
	disabled.border_width_left = 3
	disabled.border_color = BORDER
	_margins(disabled, 16, 8)

	for type: String in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, _empty())
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, ACCENT_GLOW)
		t.set_color("font_pressed_color", type, ACCENT_GLOW)
		t.set_color("font_disabled_color", type, TEXT_FAINT)
		t.set_font_size("font_size", type, FONT_BODY)


func _style_labels(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)
	t.set_font_size("font_size", "Label", FONT_BODY)
	t.set_color("font_outline_color", "Label", BACKDROP)

	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font_size("normal_font_size", "RichTextLabel", FONT_SMALL)
	t.set_font_size("bold_font_size", "RichTextLabel", FONT_SMALL)


func _style_panels(t: Theme) -> void:
	var panel := _box(PANEL, BORDER)
	_margins(panel, 20, 16)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", _box(PANEL, BORDER))

	# Popups (the dropdown list, dialogs) sit above everything, so they get a
	# brighter edge to lift them off whatever is behind.
	var popup := _box(PANEL.darkened(0.2), BORDER_BRIGHT)
	_margins(popup, 6, 6)
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("panel", "PopupPanel", popup)


func _style_sliders(t: Theme) -> void:
	var track := _box(BACKDROP, BORDER)
	track.content_margin_top = 4.0
	track.content_margin_bottom = 4.0
	track.set_corner_radius_all(2)

	var filled := _box(ACCENT_DIM, ACCENT_DIM)
	filled.set_corner_radius_all(2)

	var grabber := _box(ACCENT, ACCENT_GLOW)
	grabber.set_corner_radius_all(CORNER)

	for type: String in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", type, track)
		t.set_stylebox("grabber_area", type, filled)
		t.set_stylebox("grabber_area_highlight", type, _box(ACCENT, ACCENT))
		t.set_stylebox("grabber", type, grabber)
		t.set_stylebox("grabber_highlight", type, _box(ACCENT_GLOW, ACCENT_GLOW))


func _style_toggles(t: Theme) -> void:
	for type: String in ["CheckButton", "CheckBox"]:
		t.set_stylebox("normal", type, _empty())
		t.set_stylebox("hover", type, _empty())
		t.set_stylebox("pressed", type, _empty())
		t.set_stylebox("focus", type, _empty())
		t.set_color("font_color", type, TEXT_DIM)
		t.set_color("font_hover_color", type, TEXT)
		t.set_color("font_pressed_color", type, ACCENT)
		t.set_font_size("font_size", type, FONT_BODY)


func _style_dropdowns(t: Theme) -> void:
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", ACCENT_GLOW)
	t.set_color("font_separator_color", "PopupMenu", TEXT_FAINT)
	t.set_font_size("font_size", "PopupMenu", FONT_BODY)
	var highlight := _box(ACCENT_DIM.darkened(0.3), ACCENT_DIM)
	t.set_stylebox("hover", "PopupMenu", highlight)


func _style_scrollbars(t: Theme) -> void:
	var track := _box(BACKDROP.lightened(0.03), BACKDROP)
	track.set_corner_radius_all(2)
	var grabber := _box(BORDER_BRIGHT, BORDER_BRIGHT)
	grabber.set_corner_radius_all(2)
	var grabber_hover := _box(ACCENT_DIM, ACCENT_DIM)
	grabber_hover.set_corner_radius_all(2)

	for type: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("grabber", type, grabber)
		t.set_stylebox("grabber_highlight", type, grabber_hover)
		t.set_stylebox("grabber_pressed", type, _box(ACCENT, ACCENT))


func _style_progress(t: Theme) -> void:
	var background := _box(BACKDROP, BORDER)
	background.set_corner_radius_all(2)
	var fill := _box(GOOD, GOOD)
	fill.set_corner_radius_all(2)
	t.set_stylebox("background", "ProgressBar", background)
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_color("font_color", "ProgressBar", TEXT)


func _style_tooltips(t: Theme) -> void:
	var box := _box(BACKDROP, ACCENT_DIM)
	_margins(box, 12, 8)
	t.set_stylebox("panel", "TooltipPanel", box)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", FONT_SMALL)


func _style_dialogs(t: Theme) -> void:
	var panel := _box(PANEL, BORDER_BRIGHT)
	_margins(panel, 20, 16)
	t.set_stylebox("panel", "AcceptDialog", panel)
	t.set_color("title_color", "Window", TEXT)
	t.set_font_size("title_font_size", "Window", FONT_LABEL)
	t.set_stylebox("embedded_border", "Window", panel)


# --------------------------------------------------------------- helpers

static func _box(fill: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(CORNER)
	return s


static func _empty() -> StyleBoxEmpty:
	return StyleBoxEmpty.new()


static func _margins(style: StyleBoxFlat, horizontal: float, vertical: float) -> void:
	style.content_margin_left = horizontal
	style.content_margin_right = horizontal
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical


# ------------------------------------------------------- shared constructors
#
# The menus build a lot of headings and body text; these keep them consistent
# without every screen repeating the same four override calls.

static func title(text: String) -> Label:
	return _label(text, FONT_TITLE, TEXT)


static func heading(text: String) -> Label:
	return _label(text, FONT_HEADING, ACCENT)


static func body(text: String) -> Label:
	return _label(text, FONT_BODY, TEXT_DIM)


static func small(text: String) -> Label:
	return _label(text, FONT_SMALL, TEXT_FAINT)


static func _label(text: String, size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	return label


## A horizontal rule, for separating sections of a menu.
static func rule() -> Control:
	var line := ColorRect.new()
	line.color = BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return line
