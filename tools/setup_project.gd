extends SceneTree
## setup_project.gd - writes the default input map into project.godot.
##
## Run it once after cloning, from the project root:
##   godot --headless --script res://tools/setup_project.gd
##
## Why this exists instead of a hand-written [input] block: Godot serializes
## InputEvent objects into project.godot with every property spelled out, and
## that property list changes between engine versions. Letting the engine
## write it guarantees the bindings load cleanly on whatever build you have.
##
## Re-run it any time you want to restore default bindings. It overwrites only
## the "input/*" settings and leaves everything else in project.godot alone.


func _initialize() -> void:
	print("Push the Boulder - writing default input map...")

	# --- Walking (also used to steer the boulder while pushing) ---
	_action("move_forward", [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)])
	_action("move_back",    [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)])
	_action("move_left",    [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_action("move_right",   [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)])

	# --- The verb of the game. W is bound to both move_forward and push; the
	#     player script decides which applies from whether the boulder is in
	#     reach, so the key does the obvious thing in both situations. ---
	_action("push", [
		_key(KEY_W),
		_mouse(MOUSE_BUTTON_LEFT),
		_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0),
		_pad(JOY_BUTTON_A),
	])

	# --- Camera / view ---
	_action("toggle_third_person", [_key(KEY_V), _pad(JOY_BUTTON_Y)])

	# --- Menus and tools ---
	_action("pause",          [_key(KEY_ESCAPE), _pad(JOY_BUTTON_START)])
	_action("toggle_shop",    [_key(KEY_TAB), _pad(JOY_BUTTON_X)])
	_action("debug_overlay",  [_key(KEY_F9)])
	_action("restart_run",    [_key(KEY_R)])

	var err := ProjectSettings.save()
	if err != OK:
		printerr("FAILED to save project.godot (error %d)" % err)
		quit(1)
		return

	print("Wrote %d actions. Done." % _written)
	quit(0)


var _written: int = 0


## Registers one action, replacing any existing definition of the same name.
func _action(action_name: String, events: Array, deadzone: float = 0.25) -> void:
	ProjectSettings.set_setting("input/" + action_name, {
		"deadzone": deadzone,
		"events": events,
	})
	_written += 1


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	# physical_keycode keeps bindings correct on AZERTY/QWERTZ layouts.
	e.physical_keycode = code
	return e


func _mouse(button: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	return e


func _pad(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	return e


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e
