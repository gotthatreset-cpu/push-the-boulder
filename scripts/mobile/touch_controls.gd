class_name TouchControls
extends CanvasLayer
## On-screen controls, for a game that was entirely keyboard-driven.
##
## THE WHOLE GAME IS ONE BUTTON HELD DOWN. That is lucky: the natural touch
## control is "hold anywhere on the hill", which needs no thumbstick, no
## on-screen D-pad and no tutorial. Everything else - the shop, the pause
## menu, going again - is a tap target in a corner.
##
## Rather than read touches and call into the game, this FEEDS THE INPUT MAP:
## a touch presses the same "push" action the spacebar does. So there is one
## code path for input, the desktop build is unaffected, and the playtests -
## which drive the game with Input.action_press - exercise exactly what a
## thumb does.
##
## Nothing here draws on a desktop build unless Platform.force_touch is on.

## How much of the screen height, from the bottom, counts as "the hill" and
## so as the push area. The top strip is left alone for the HUD.
const PUSH_AREA_TOP := 0.22
## Side of a corner button, in multiples of a comfortable tap target.
const BUTTON_SCALE := 1.15
## Room the stamina bar takes between the upgrade row and these buttons.
const STAMINA_ROW := 56.0
## Runs that show the reminder about holding.
const HINT_RUNS := 3

var _push_touches: Dictionary = {}
var _buttons: Control
var _shop_button: Button
var _pause_button: Button
var _again_button: Button
var _hint: Label
var _pressed_visual: Panel


func _ready() -> void:
	# Above the HUD and BELOW the shop (5) and pause menu (8). It was 50, which
	# drew these buttons over the top of both - where they could be seen but
	# not pressed, because the game behind them is paused.
	layer = 3
	name = "TouchControls"
	visible = Platform.touch
	if not Platform.touch:
		# Still built, so turning force_touch on at runtime works, but it
		# neither draws nor eats input.
		set_process_unhandled_input(false)

	_build()
	UiTheme.apply_to(self)
	Platform.safe_area_changed.connect(_on_safe_area_changed)
	EventBus.run_started.connect(_on_run_started)
	EventBus.run_ended.connect(_on_run_ended)
	# The upgrade row's height scales with the viewport, and this layout
	# reserves room for it, so a resize has to re-run it.
	get_viewport().size_changed.connect(_relayout_soon)
	_layout()
	# Again next frame: the row lives on another CanvasLayer and may not be
	# built yet, in which case the first pass reserved nothing for it.
	_relayout_soon()


func _exit_tree() -> void:
	# A touch held while the scene changes would otherwise leave the push
	# action stuck down forever.
	_release_all()
	if Platform.safe_area_changed.is_connected(_on_safe_area_changed):
		Platform.safe_area_changed.disconnect(_on_safe_area_changed)
	if EventBus.run_started.is_connected(_on_run_started):
		EventBus.run_started.disconnect(_on_run_started)
	if EventBus.run_ended.is_connected(_on_run_ended):
		EventBus.run_ended.disconnect(_on_run_ended)


func _build() -> void:
	# A dim flash under the thumb, so a press is visibly registered even when
	# the rock is too tired to move.
	_pressed_visual = Panel.new()
	_pressed_visual.name = "PushFlash"
	_pressed_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pressed_visual.modulate = Color(1, 1, 1, 0)
	var flash_style := StyleBoxFlat.new()
	flash_style.bg_color = Color(1.0, 0.92, 0.70, 0.07)
	_pressed_visual.add_theme_stylebox_override("panel", flash_style)
	add_child(_pressed_visual)

	_buttons = Control.new()
	_buttons.name = "Buttons"
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_buttons)

	_shop_button = _make_button("Upgrades", _on_shop)
	_pause_button = _make_button("| |", _on_pause)
	_again_button = _make_button("Go again", _on_again)
	_again_button.visible = false

	_hint = Label.new()
	_hint.name = "Hint"
	# He pushes on his own. Holding is a harder shove that tires him sooner.
	_hint.text = "hold to shove harder - it empties the bar faster"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", UiTheme.TEXT)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_hint.add_theme_constant_override("outline_size", 5)
	_buttons.add_child(_hint)


func _make_button(text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(handler)
	_buttons.add_child(button)
	return button


func _on_power_bar_changed(_height: float) -> void:
	_relayout_soon()


func _on_safe_area_changed(_area: Rect2i) -> void:
	_layout()


## Re-run the layout once the current frame has settled.
func _relayout_soon() -> void:
	_layout.call_deferred()


## Place everything inside the safe area.
##
## The insets are what keep the Grit counter out from under the Dynamic
## Island and the "Go again" button off the home indicator, where iOS steals
## the swipe.
func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	var tap := Platform.tap_size()
	var side := tap * BUTTON_SCALE
	var margin := tap * 0.35

	# The upgrade row owns the bottom of the screen. Without reserving its
	# height these buttons sit directly on top of the cards - and on a phone
	# the row is several hundred logical pixels tall, so it is most of them.
	# Asked for rather than assumed, because the row's height scales with the
	# viewport.
	var reserved := 0.0
	var bar := get_tree().get_first_node_in_group("upgrade_bar") as UpgradeBar
	if bar != null:
		reserved = bar.current_height() + STAMINA_ROW
	var powers := get_tree().get_first_node_in_group("power_bar") as PowerBar
	if powers != null:
		reserved += powers.current_height()
		if not powers.bar_height_changed.is_connected(_on_power_bar_changed):
			powers.bar_height_changed.connect(_on_power_bar_changed)

	_pressed_visual.position = Vector2(0.0, view.y * PUSH_AREA_TOP)
	_pressed_visual.size = Vector2(
		view.x, maxf(view.y * (1.0 - PUSH_AREA_TOP) - reserved, 0.0)
	)

	_buttons.position = Vector2.ZERO
	_buttons.size = view

	var left := Platform.inset_left() + margin
	var right := view.x - Platform.inset_right() - margin
	# The row's height already includes the home indicator.
	var bottom := view.y - margin - maxf(reserved, Platform.inset_bottom())

	_pause_button.size = Vector2(side, side)
	# Top right. The top left belongs to the Grit and height readouts, and
	# this used to sit on top of them.
	_pause_button.position = Vector2(
		right - side, Platform.inset_top() + margin
	)

	# One row: going again on the left, the full upgrade screen on the right.
	# Centring "Go again" made the two overlap on an upright phone.
	_shop_button.size = Vector2(side * 2.2, side)
	_shop_button.position = Vector2(
		right - _shop_button.size.x, bottom - side
	)

	_again_button.size = Vector2(side * 2.4, side)
	_again_button.position = Vector2(left, bottom - side)

	_hint.size = Vector2(view.x, tap)
	# Upright, the strip above the buttons is where he and the rock are, so it
	# goes up into the sky instead - below the notices, which the HUD starts
	# 156 under the notch and which are at most 90 tall.
	_hint.position = Vector2(
		0.0,
		maxf(view.y * 0.31, float(Platform.inset_top()) + 156.0 + 94.0)
			if Platform.is_portrait() else bottom - side - tap)
	_hint.add_theme_font_size_override("font_size", UiTheme.FONT_BODY)


# --- input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	var touch_event := event as InputEventScreenTouch
	if touch_event != null:
		if touch_event.pressed:
			if _is_push_area(touch_event.position):
				_press(touch_event.index)
		else:
			_release(touch_event.index)
		return

	# A mouse works too, so the layout can be checked on a desktop build
	# without a device.
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		if click.pressed and _is_push_area(click.position):
			_press(-1)
		elif not click.pressed:
			_release(-1)


## Is this point on the hill rather than on a button?
func _is_push_area(at: Vector2) -> bool:
	var view := get_viewport().get_visible_rect().size
	if at.y < view.y * PUSH_AREA_TOP:
		return false
	for button: Button in [_shop_button, _pause_button, _again_button]:
		if button.visible and Rect2(button.position, button.size).has_point(at):
			return false
	return true


func _press(index: int) -> void:
	_push_touches[index] = true
	if not Input.is_action_pressed("push"):
		Input.action_press("push")
	_set_flash(true)


func _release(index: int) -> void:
	_push_touches.erase(index)
	if _push_touches.is_empty():
		# MULTI-TOUCH MATTERS HERE. A second finger landing and lifting must
		# not stop the push while the first is still down, which is exactly
		# what happens if you track a single boolean.
		Input.action_release("push")
		_set_flash(false)


func _release_all() -> void:
	_push_touches.clear()
	if Input.is_action_pressed("push"):
		Input.action_release("push")


func _set_flash(on: bool) -> void:
	if _pressed_visual == null:
		return
	create_tween().tween_property(
		_pressed_visual, "modulate:a", 1.0 if on else 0.0, 0.12
	)


func _notification(what: int) -> void:
	# Backgrounding the app with a thumb down must not leave the rock being
	# pushed by a ghost while the player is in another app.
	if what == NOTIFICATION_APPLICATION_PAUSED \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_all()
		_set_flash(false)


# --- buttons ---------------------------------------------------------------

func _on_shop() -> void:
	_release_all()
	_fire("toggle_shop")


func _on_pause() -> void:
	_release_all()
	_fire("pause")


func _on_again() -> void:
	_release_all()
	_fire("restart_run")


## Send the action the keyboard would have sent, so the menus need no
## knowledge that a touch happened.
func _fire(action: String) -> void:
	Input.action_press(action)
	await get_tree().process_frame
	Input.action_release(action)


func _on_run_started() -> void:
	_again_button.visible = false
	# Once you know, it is a line of text in the way of the view.
	_hint.visible = GameState.total_runs <= HINT_RUNS


func _on_run_ended(_peak: float, _grit: float) -> void:
	_again_button.visible = true
	_hint.visible = false
