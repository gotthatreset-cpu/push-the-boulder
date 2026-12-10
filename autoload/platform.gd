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


## Logical width the UI is laid out in, in viewport units, once scaled.
##
## NOT AN AESTHETIC CHOICE - it is dictated by the widest thing the UI
## contains. The menu buttons carry a hard custom_minimum_size of 420 units
## and the title rule is 430, so a design width of 430 left literally no room
## for margins and pushed the title off the side of the screen. 560 fits the
## button column with room either side.
##
## On a 375 pt phone at 2x this makes the smallest 13-unit font about 17
## device pixels, which is comfortably readable.
const DESIGN_SHORT_AXIS := 560.0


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

	_apply_ui_scale()
	_refresh_safe_area()
	get_tree().root.size_changed.connect(_on_resized)


func _on_resized() -> void:
	_apply_ui_scale()
	_refresh_safe_area()


## The UI is scaled by Godot's own stretch, not here.
##
## There WAS a content_scale_factor applied here, and it was a mistake: the
## project already stretches a fixed design size onto the screen, so scaling
## the Control layer on top of that meant two mechanisms resizing the same UI
## against each other. The result on a phone was a menu both too large and
## clipped at the same time.
##
## The design size is now portrait (720x1280), which is what the stretch
## needs to produce a sensible phone layout, and this is left at 1.0.
func _apply_ui_scale() -> void:
	var root := get_tree().root
	if root != null:
		root.content_scale_factor = 1.0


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
