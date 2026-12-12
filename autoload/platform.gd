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


## The canvas the UI is laid out on, which depends on how the window is held.
##
## The project stretches a fixed base size onto the screen with aspect
## "expand". One base cannot serve both shapes: 1600x900 on an upright phone
## scales by WIDTH, so every label comes out at about a third of its size.
## That is what shipped in 1.0.0 and 1.0.1 - this file still described a
## portrait base that the 2D conversion had replaced.
##
## 500 wide makes the 13-unit small font about 10 pt on an iPhone and the
## body font about 12. It is also the width every panel has to fit inside.
const LANDSCAPE_BASE := Vector2i(1600, 900)
const PORTRAIT_BASE := Vector2i(500, 900)

## Pretend to have an iPhone's Dynamic Island and home indicator, so the
## inset handling can be looked at on a monitor. --notch on the command line.
var fake_notch: bool = false


func _ready() -> void:
	var name := OS.get_name()
	ios = name == "iOS"
	touch = _detect_touch(name)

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
	fake_notch = OS.get_cmdline_user_args().has("--notch")

	_apply_ui_scale()
	_refresh_safe_area()
	get_tree().root.size_changed.connect(_on_resized)


func _on_resized() -> void:
	_apply_ui_scale()
	_refresh_safe_area()


## Pick the base for the window's shape. Godot's own stretch does the rest.
func _apply_ui_scale() -> void:
	var root := get_tree().root
	if root == null:
		return
	var wanted := PORTRAIT_BASE if root.size.y > root.size.x else LANDSCAPE_BASE
	if root.content_scale_size != wanted:
		root.content_scale_size = wanted


## Is this a phone or tablet, rather than a desktop that happens to have a
## touchscreen? Decides which settings and buttons make sense to offer: a
## touch laptop still has a window, a keyboard and a desktop to quit to.
func is_handheld() -> bool:
	return force_touch or OS.has_feature("mobile") \
		or OS.has_feature("web_ios") or OS.has_feature("web_android")


## Is the screen taller than it is wide?
func is_portrait() -> bool:
	var view := get_viewport().get_visible_rect().size
	return view.y > view.x


## Centre a panel in the safe area, no bigger than `largest`, shrinking to
## leave `margin` round the edge on a screen that cannot hold it.
func fit(control: Control, largest: Vector2, margin: float = 12.0) -> void:
	if control == null:
		return
	var room := Rect2(safe_area).grow(-margin)
	var size := largest.min(room.size)
	control.set_anchors_preset(Control.PRESET_TOP_LEFT)
	control.size = size
	control.position = room.get_center() - size * 0.5


func _set_force_touch(value: bool) -> void:
	force_touch = value
	touch = value or _detect_touch(OS.get_name())
	_apply_ui_scale()
	_refresh_safe_area()


## Is this a touch device?
##
## ASKING THE OS NAME IS NOT ENOUGH, and getting this wrong makes the game
## unplayable rather than merely awkward. A web build running in Safari on an
## iPhone reports its OS as "Web", not "iOS" - so a check for the platform
## name alone showed no touch controls at all on the one device most likely
## to be running the web build, and the game has no other way to push the
## rock.
##
## DisplayServer.is_touchscreen_available() answers the question actually
## being asked: can this thing be touched.
func _detect_touch(platform_name: String) -> bool:
	if platform_name == "iOS" or platform_name == "Android":
		return true
	return DisplayServer.is_touchscreen_available()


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

	if fake_notch:
		# An iPhone 15: 59 pt at the top and 34 at the bottom, of 852.
		var top := roundi(view_size.y * 59.0 / 852.0)
		var bottom := roundi(view_size.y * 34.0 / 852.0)
		_set_area(Rect2i(
			0, top, roundi(view_size.x), roundi(view_size.y) - top - bottom
		))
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


## A comfortable tap target: Apple's 44 points, in viewport units.
##
## Points, not device pixels. This used to compare against the pixel height,
## which on a 3x phone made a "44" that was really about 15 points and was
## then clamped back up - so the buttons never grew at all.
func tap_size() -> float:
	if not touch:
		return 44.0
	var view := get_viewport().get_visible_rect().size
	var screen := Vector2(DisplayServer.window_get_size())
	var density := DisplayServer.screen_get_scale()
	if screen.x <= 0.0 or density <= 1.0:
		# No point size to be had (a desktop preview): assume a phone, 393 pt.
		return maxf(44.0 * minf(view.x, view.y) / 393.0, 44.0) \
			if is_portrait() else 44.0
	return maxf(44.0 * density * view.x / screen.x, 44.0)
