class_name SettingsPanel
extends VBoxContainer
## The options UI, built entirely in code.
##
## Used by both the pause menu and the main menu, which is why it is a plain
## VBoxContainer rather than its own screen: whoever shows it decides where it
## sits and what is behind it.
##
## Every control writes straight through to Settings and Settings saves
## immediately, so there is no Apply button and no way to lose a change by
## closing the window. The only thing that needs confirming is a rebind, and
## that confirms itself by waiting for a key.
##
## KEY REBINDING
##
## Clicking a binding puts the panel in capture mode: the next key or mouse
## button pressed becomes the binding. Escape cancels. A key already used by
## another action is refused and says which one has it, rather than silently
## stealing it and leaving the player unable to walk forward.

const ROW_HEIGHT := 32.0
const LABEL_WIDTH := 240.0
const CONTROL_WIDTH := 300.0

## The action currently waiting for a key, or "" when not capturing.
var _capturing: String = ""
var _capture_button: Button
var _binding_buttons: Dictionary = {}  # action -> Button
var _conflict_label: Label

signal closed


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_build()
	Settings.bindings_changed.connect(_refresh_bindings)


func _exit_tree() -> void:
	if Settings.bindings_changed.is_connected(_refresh_bindings):
		Settings.bindings_changed.disconnect(_refresh_bindings)


# ------------------------------------------------------------ key capture

func _input(event: InputEvent) -> void:
	if _capturing.is_empty():
		return
	if not event.is_pressed() or event.is_echo():
		return
	if not (event is InputEventKey or event is InputEventMouseButton):
		return

	get_viewport().set_input_as_handled()

	# Escape cancels rather than binding - otherwise the first thing anyone
	# does is accidentally bind Escape and lose the pause menu.
	if event is InputEventKey \
			and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		_end_capture("")
		return

	var action := _capturing
	var clash := Settings.conflicting_action(action, event)
	if not clash.is_empty():
		_end_capture("%s is already used by %s" % [
			Settings.binding_text(clash), _action_label(clash)
		])
		return

	Settings.rebind(action, event)
	_end_capture("")


func _begin_capture(action: String, button: Button) -> void:
	_capturing = action
	_capture_button = button
	button.text = "Press a key..."
	if _conflict_label != null:
		_conflict_label.text = "Escape to cancel."


func _end_capture(message: String) -> void:
	_capturing = ""
	_capture_button = null
	if _conflict_label != null:
		_conflict_label.text = message
	_refresh_bindings()


func is_capturing() -> bool:
	return not _capturing.is_empty()


# ------------------------------------------------------------------- building

func _build() -> void:
	for child: Node in get_children():
		child.queue_free()
	_binding_buttons.clear()

	_heading("Display")
	_check("Fullscreen", Settings.fullscreen, func(on: bool) -> void:
		Settings.fullscreen = on
		Settings.apply_display()
		Settings.save_settings()
	)
	_dropdown(
		"Resolution", Settings.resolution_names(), Settings.resolution_index,
		func(index: int) -> void:
			Settings.resolution_index = index
			Settings.apply_display()
			Settings.save_settings()
	)
	_check("V-Sync", Settings.vsync, func(on: bool) -> void:
		Settings.vsync = on
		Settings.apply_display()
		Settings.save_settings()
	)
	_dropdown(
		"Quality", Settings.QUALITY_NAMES, Settings.quality,
		func(index: int) -> void:
			Settings.quality = index
			Settings.apply_quality()
			Settings.save_settings()
	)

	_heading("Camera")

	# NOTE: the setter lambdas are hoisted into locals rather than written
	# inline. GDScript cannot parse a multi-line lambda that is followed by
	# another argument - the dedent before the comma is a syntax error - so a
	# multi-line lambda has to be either the last argument or a variable.
	var on_fov := func(value: float) -> void:
		Settings.fov = value
		Settings.changed.emit()
		Settings.save_settings()
	_slider(
		"Field of view", Settings.fov, 60.0, 110.0, 1.0, on_fov,
		func(value: float) -> String: return "%d" % roundi(value)
	)

	var on_sensitivity := func(value: float) -> void:
		Settings.mouse_sensitivity = value
		Settings.changed.emit()
		Settings.save_settings()
	_slider(
		"Mouse sensitivity", Settings.mouse_sensitivity, 0.0004, 0.008, 0.0001,
		on_sensitivity,
		# The raw number is radians per pixel and means nothing to anyone, so
		# it is shown as a share of the default.
		func(value: float) -> String: return "%.2fx" % (value / 0.0022)
	)
	_check("Head bob", Settings.head_bob, func(on: bool) -> void:
		Settings.head_bob = on
		Settings.changed.emit()
		Settings.save_settings()
	)
	_check("Invert look", Settings.invert_y, func(on: bool) -> void:
		Settings.invert_y = on
		Settings.changed.emit()
		Settings.save_settings()
	)

	_heading("Audio")
	_volume("Master", AudioManager.BUS_MASTER)
	_volume("Music", AudioManager.BUS_MUSIC)
	_volume("Effects", AudioManager.BUS_SFX)
	_volume("Ambience", AudioManager.BUS_AMBIENCE)

	_heading("Gameplay")
	_check("Floating numbers", Settings.show_damage_numbers,
		func(on: bool) -> void:
			Settings.show_damage_numbers = on
			Settings.changed.emit()
			Settings.save_settings()
	)
	_check("Restart runs automatically", Settings.auto_restart,
		func(on: bool) -> void:
			Settings.auto_restart = on
			Settings.changed.emit()
			Settings.save_settings()
	)

	_heading("Controls")
	_conflict_label = Label.new()
	_conflict_label.add_theme_font_size_override("font_size", 13)
	_conflict_label.add_theme_color_override("font_color", Color(0.85, 0.6, 0.5))
	add_child(_conflict_label)

	for action: String in Settings.BINDABLE:
		_binding(action)

	var reset := Button.new()
	reset.text = "Reset all controls"
	reset.focus_mode = Control.FOCUS_NONE
	reset.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	reset.pressed.connect(func() -> void:
		AudioManager.click()
		Settings.reset_all_bindings()
	)
	add_child(reset)

	var reset_all := Button.new()
	reset_all.text = "Reset everything to defaults"
	reset_all.focus_mode = Control.FOCUS_NONE
	reset_all.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	reset_all.pressed.connect(func() -> void:
		AudioManager.click()
		Settings.reset_to_defaults()
		_build()
	)
	add_child(reset_all)


func _heading(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 19)
	label.add_theme_color_override("font_color", Color(0.95, 0.90, 0.78))
	add_child(label)


## One label-plus-control row. Returns the right-hand side to fill in.
func _row(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	add_child(row)

	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(LABEL_WIDTH, 0.0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.72, 0.70, 0.67))
	row.add_child(label)

	return row


func _check(text: String, value: bool, on_toggle: Callable) -> void:
	var row := _row(text)
	var box := CheckButton.new()
	box.button_pressed = value
	box.focus_mode = Control.FOCUS_NONE
	box.toggled.connect(func(pressed: bool) -> void:
		AudioManager.click()
		on_toggle.call(pressed)
	)
	row.add_child(box)


func _dropdown(
	text: String, options: Array, selected: int, on_select: Callable
) -> void:
	var row := _row(text)
	var menu := OptionButton.new()
	menu.focus_mode = Control.FOCUS_NONE
	menu.custom_minimum_size = Vector2(CONTROL_WIDTH, 0.0)
	for option: Variant in options:
		menu.add_item(String(option))
	menu.selected = clampi(selected, 0, options.size() - 1)
	menu.item_selected.connect(func(index: int) -> void:
		AudioManager.click()
		on_select.call(index)
	)
	row.add_child(menu)


func _slider(
	text: String, value: float, minimum: float, maximum: float, step: float,
	on_change: Callable, format: Callable
) -> void:
	var row := _row(text)

	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.value = value
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(CONTROL_WIDTH - 70.0, 0.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)

	var readout := Label.new()
	readout.text = String(format.call(value))
	readout.custom_minimum_size = Vector2(62.0, 0.0)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	readout.add_theme_font_size_override("font_size", 15)
	readout.add_theme_color_override("font_color", Color(0.90, 0.88, 0.84))
	row.add_child(readout)

	slider.value_changed.connect(func(new_value: float) -> void:
		readout.text = String(format.call(new_value))
		on_change.call(new_value)
	)


## A volume row. Reads the bus itself rather than the Settings field, so the
## slider cannot disagree with what you are hearing.
func _volume(text: String, bus_name: String) -> void:
	var on_change := func(value: float) -> void:
		AudioManager.set_bus_volume(bus_name, value)
		match bus_name:
			AudioManager.BUS_MASTER:
				Settings.volume_master = value
			AudioManager.BUS_MUSIC:
				Settings.volume_music = value
			AudioManager.BUS_SFX:
				Settings.volume_sfx = value
			AudioManager.BUS_AMBIENCE:
				Settings.volume_ambience = value
		Settings.save_settings()

	_slider(
		text, AudioManager.get_bus_volume(bus_name), 0.0, 1.0, 0.01, on_change,
		func(value: float) -> String: return "%d%%" % roundi(value * 100.0)
	)


func _binding(action: String) -> void:
	var row := _row(_action_label(action))

	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(CONTROL_WIDTH - 100.0, 0.0)
	button.text = Settings.binding_text(action)
	button.pressed.connect(func() -> void:
		AudioManager.click()
		_begin_capture(action, button)
	)
	row.add_child(button)
	_binding_buttons[action] = button

	var clear := Button.new()
	clear.text = "Default"
	clear.focus_mode = Control.FOCUS_NONE
	clear.custom_minimum_size = Vector2(92.0, 0.0)
	clear.pressed.connect(func() -> void:
		AudioManager.click()
		Settings.reset_binding(action)
	)
	row.add_child(clear)


func _refresh_bindings() -> void:
	for action: String in _binding_buttons:
		var button: Button = _binding_buttons[action]
		if is_instance_valid(button):
			button.text = Settings.binding_text(action)


## Action names are snake_case internally; the menu shows them as English.
static func _action_label(action: String) -> String:
	match action:
		"push":
			return "Push"
		"move_forward":
			return "Walk forward"
		"move_back":
			return "Walk back"
		"move_left":
			return "Steer left"
		"move_right":
			return "Steer right"
		"toggle_shop":
			return "Upgrades"
		"toggle_third_person":
			return "Third person"
		"restart_run":
			return "Restart run"
		"pause":
			return "Pause"
		"debug_overlay":
			return "Debug overlay"
		_:
			return action.capitalize()
