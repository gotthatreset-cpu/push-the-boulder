extends Node
## What kind of machine are we on, and where is it safe to draw?
##
## One place answers both, so no other file has to test OS.get_name() and
## none of them can disagree. Everything here is readable in a headless test,
## which is why `touch` can be forced.

## True on a phone or tablet, or when a desktop build is pretending to be one
## for testing.
var touch: bool = false
## True on iOS specifically. Some of this applies to Android too, but only iOS
## is claimed here because only iOS has been worked through.
var ios: bool = false

## The rectangle not covered by a notch, a Dynamic Island or a home
## indicator, in pixels. On a desktop this is the whole window.
var safe_area: Rect2i = Rect2i()

## Emitted when the safe area changes - a rotation, or the window resizing.
signal safe_area_changed(area: Rect2i)

## Set true to make a desktop build behave like a phone, for testing the touch
## layout without a device.
var force_touch: bool = false: set = _set_force_touch


## Logical width the UI is designed against, in viewport units. The theme's
## font sizes and paddings are tuned for roughly this much width on the short
## axis, so matching it on a phone makes the UI the same apparent size as it
## is on a monitor.
const DESIGN_SHORT_AXIS := 430.0


func _ready() -> void:
	var name := OS.get_name()
	ios = name == "iOS"
	touch = ios or name == "Android"

	# --touch-preview makes a desktop build lay itself out like a phone.
	#
	# Worth having because an iOS build cannot be produced on Windows at all,
	# so this is the only way to look at the touch layout without a Mac. The
	# mouse drives the push area, and the safe-area insets stay zero because
	# a monitor has no notch - so it shows the layout, not the notch
	# handling.
	if OS.get_cmdline_args().has("--touch-preview") 			or OS.get_cmdline_user_args().has("--touch-preview"):
		touch = true
		force_touch = true

	_apply_ui_scale()
	_refresh_safe_area()
	get_tree().root.size_changed.connect(_on_resized)


func _on_resized() -> void:
	_apply_ui_scale()
	_refresh_safe_area()


## THE UI WAS DESIGNED FOR A MONITOR AND IS UNREADABLE ON A PHONE WITHOUT
## THIS.
##
## The theme's smallest font is 13 units. With the project's 1600-unit-wide
## base stretched onto a 1170 px portrait screen, one unit is about 0.73
## device pixels, so that font lands at roughly 9 px - illegible. Rather than
## rewrite every size in the theme, the whole Control layer is scaled once,
## here, which also fixes paddings, borders and tap targets together.
##
## Desktop is left alone: a factor of 1.0 changes nothing.
func _apply_ui_scale() -> void:
	var root := get_tree().root
	if root == null:
		return
	if not touch:
		root.content_scale_factor = 1.0
		return
	var screen := DisplayServer.window_get_size()
	var short_axis := float(mini(screen.x, screen.y))
	if short_axis <= 0.0:
		return
	root.content_scale_factor = clampf(
		short_axis / DESIGN_SHORT_AXIS, 1.0, 4.0
	)


func _set_force_touch(value: bool) -> void:
	force_touch = value
	var name := OS.get_name()
	touch = value or name == "iOS" or name == "Android"
	_apply_ui_scale()
	_refresh_safe_area()


## Where it is safe to put something the player must be able to see or tap.
##
## DisplayServer reports the usable rectangle in SCREEN pixels, which is not
## the same as the viewport when the window is stretched - so the result is
## rescaled into viewport space. Getting this wrong puts the Grit counter
## under the Dynamic Island, where it is invisible on exactly the devices
## most people own.
func _refresh_safe_area() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	var view_size := viewport.get_visible_rect().size
	var fallback := Rect2i(Vector2i.ZERO, Vector2i(view_size))

	if not touch:
		_set_area(fallback)
		return

	var raw := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.window_get_size()
	if raw.size.x <= 0 or raw.size.y <= 0 or screen.x <= 0 or screen.y <= 0:
		_set_area(fallback)
		return

	var scale := Vector2(
		view_size.x / float(screen.x), view_size.y / float(screen.y)
	)
	_set_area(Rect2i(
		Vector2i(roundi(raw.position.x * scale.x), roundi(raw.position.y * scale.y)),
		Vector2i(roundi(raw.size.x * scale.x), roundi(raw.size.y * scale.y))
	))


func _set_area(area: Rect2i) -> void:
	if area == safe_area:
		return
	safe_area = area
	safe_area_changed.emit(area)


## Insets from each edge, which is usually what a layout actually wants.
func inset_top() -> int:
	return maxi(safe_area.position.y, 0)


func inset_bottom() -> int:
	var viewport := get_viewport()
	if viewport == null:
		return 0
	var height := int(viewport.get_visible_rect().size.y)
	return maxi(height - (safe_area.position.y + safe_area.size.y), 0)


func inset_left() -> int:
	return maxi(safe_area.position.x, 0)


func inset_right() -> int:
	var viewport := get_viewport()
	if viewport == null:
		return 0
	var width := int(viewport.get_visible_rect().size.x)
	return maxi(width - (safe_area.position.x + safe_area.size.x), 0)


## A comfortable tap target. Apple's own guidance is 44 points; this is in
## viewport pixels, scaled from the window so it stays a thumb's width.
func tap_size() -> float:
	var viewport := get_viewport()
	if viewport == null or not touch:
		return 44.0
	var screen := DisplayServer.window_get_size()
	if screen.y <= 0:
		return 44.0
	var scale := viewport.get_visible_rect().size.y / float(screen.y)
	return maxf(44.0 * scale, 44.0)
