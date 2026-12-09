extends Node
## Settings - everything in the options menu, persisted separately from the
## save game. Autoloaded as "Settings", before AudioManager.
##
## WHY A SEPARATE FILE FROM save.json
##
## Settings are about this machine, not this playthrough. Deleting your save to
## start again should not reset your resolution, and a save copied to another
## computer should not drag a 4K fullscreen setting onto a laptop. So they live
## in user://settings.json and nothing in SaveManager touches them.
##
## Written immediately on every change rather than on a timer, because the
## alternative is losing a key rebinding to a crash and having no idea why.
##
## KEY REBINDING
##
## Only the FIRST keyboard/mouse event of each action is rebindable. Every
## action also has gamepad bindings, and those are left alone - someone
## rebinding "push" to the F key does not want their controller to stop
## working. The defaults are captured at boot before anything is overridden,
## so "reset to defaults" is exact rather than a second hard-coded table.

const PATH := "user://settings.json"
const VERSION := 1

## Actions the player may rebind, in the order the settings menu shows them.
const BINDABLE: Array[String] = [
	"push", "move_forward", "move_back", "move_left", "move_right",
	"toggle_shop", "toggle_third_person", "restart_run", "pause",
	"debug_overlay",
]

const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High"]

## The resolutions the menu offers. Windowed only; fullscreen uses the
## desktop's own size, which is what anyone picking fullscreen expects.
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]

# --- display ---
var fullscreen: bool = false
var resolution_index: int = 1
var vsync: bool = true
## 0 Low, 1 Medium, 2 High.
var quality: int = 2

# --- camera ---
var fov: float = 80.0
var head_bob: bool = true
var mouse_sensitivity: float = 0.0022
var invert_y: bool = false

# --- audio, as 0..1 sliders ---
var volume_master: float = 0.8
var volume_music: float = 0.6
var volume_sfx: float = 0.9
var volume_ambience: float = 0.7

# --- gameplay ---
var show_damage_numbers: bool = true
var auto_restart: bool = true

## action -> the InputEvent the player has chosen, or absent for the default.
var _bindings: Dictionary = {}
## action -> the keyboard/mouse event the project shipped with.
var _defaults: Dictionary = {}

signal changed
signal bindings_changed


func _ready() -> void:
	_capture_defaults()
	load_settings()
	apply_all()


# ------------------------------------------------------------------ defaults

## Remember the first keyboard or mouse event of every bindable action, before
## anything has had a chance to override it. This is what "reset to defaults"
## restores, so it can never drift away from what the project actually ships.
func _capture_defaults() -> void:
	for action: String in BINDABLE:
		if not InputMap.has_action(action):
			push_warning("Settings: no such action '%s'" % action)
			continue
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey or event is InputEventMouseButton:
				_defaults[action] = event.duplicate()
				break


# ----------------------------------------------------------------- applying

## Push every setting onto the engine. Called at boot and after a load.
func apply_all() -> void:
	apply_display()
	apply_quality()
	apply_audio()
	apply_bindings()
	changed.emit()


func apply_display() -> void:
	var window := _window()
	if window == null:
		return  # headless

	if fullscreen:
		window.mode = Window.MODE_FULLSCREEN
	else:
		window.mode = Window.MODE_WINDOWED
		window.size = current_resolution()
		# Re-centre, or a bigger window grows off the bottom-right.
		var screen := DisplayServer.screen_get_size()
		window.position = (screen - window.size) / 2

	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)


## Quality presets. These are the settings that actually cost frames on a
## mid-range machine: shadows, anti-aliasing and screen-space effects.
func apply_quality() -> void:
	var level := clampi(quality, 0, 2)

	# Shadow resolution, as the single biggest lever.
	var shadow_sizes: Array[int] = [2048, 4096, 8192]
	ProjectSettings.set_setting(
		"rendering/lights_and_shadows/directional_shadow/size", shadow_sizes[level]
	)

	var viewport := get_viewport()
	if viewport != null:
		viewport.msaa_3d = [
			Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X,
		][level] as Viewport.MSAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if level == 0 \
			else Viewport.SCREEN_SPACE_AA_FXAA

	# The environment's expensive effects follow the preset. ZoneVisuals owns
	# the per-zone values, so this only switches whole features on and off.
	_apply_environment_quality(level)


func _apply_environment_quality(level: int) -> void:
	for node: Node in get_tree().get_nodes_in_group("world_environment"):
		var world_env := node as WorldEnvironment
		if world_env == null or world_env.environment == null:
			continue
		var env := world_env.environment
		env.ssao_enabled = level >= 2
		env.ssil_enabled = false  # never worth it here
		env.glow_enabled = level >= 1
		env.volumetric_fog_enabled = level >= 2


func apply_audio() -> void:
	AudioManager.set_bus_volume(AudioManager.BUS_MASTER, volume_master)
	AudioManager.set_bus_volume(AudioManager.BUS_MUSIC, volume_music)
	AudioManager.set_bus_volume(AudioManager.BUS_SFX, volume_sfx)
	AudioManager.set_bus_volume(AudioManager.BUS_AMBIENCE, volume_ambience)


func current_resolution() -> Vector2i:
	return RESOLUTIONS[clampi(resolution_index, 0, RESOLUTIONS.size() - 1)]


func resolution_names() -> Array[String]:
	var names: Array[String] = []
	for size: Vector2i in RESOLUTIONS:
		names.append("%d x %d" % [size.x, size.y])
	return names


func _window() -> Window:
	if not is_inside_tree():
		return null
	return get_window()


# ------------------------------------------------------------- key rebinding

## The event currently bound to `action`, or null.
func binding_for(action: String) -> InputEvent:
	if _bindings.has(action):
		return _bindings[action]
	return _defaults.get(action)


## A human-readable name for what `action` is bound to.
func binding_text(action: String) -> String:
	var event := binding_for(action)
	if event == null:
		return "Unbound"
	if event is InputEventKey:
		var key := event as InputEventKey
		# physical_keycode, because that is what the bindings use - it is the
		# key's position, so it is right on AZERTY and QWERTZ too.
		var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
		# Translating a physical key to the label printed on THIS keyboard
		# needs a real display server. Headless has none, and calling it there
		# logs an error for every bindable action; the raw keycode name is a
		# perfectly good answer when there is no keyboard to ask about.
		if DisplayServer.get_name() != "headless":
			code = DisplayServer.keyboard_get_keycode_from_physical(code)
		return OS.get_keycode_string(code)
	if event is InputEventMouseButton:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "Left Mouse"
			MOUSE_BUTTON_RIGHT:
				return "Right Mouse"
			MOUSE_BUTTON_MIDDLE:
				return "Middle Mouse"
			_:
				return "Mouse %d" % (event as InputEventMouseButton).button_index
	return event.as_text()


## Is `event` already used by a different action? Returns that action, or "".
func conflicting_action(action: String, event: InputEvent) -> String:
	for other: String in BINDABLE:
		if other == action:
			continue
		var existing := binding_for(other)
		if existing != null and _same_event(existing, event):
			return other
	return ""


## Bind `event` to `action`. Returns false if the event is not a key or mouse
## button, or if another action already has it.
func rebind(action: String, event: InputEvent) -> bool:
	if not BINDABLE.has(action):
		return false
	if not (event is InputEventKey or event is InputEventMouseButton):
		return false
	if not conflicting_action(action, event).is_empty():
		return false

	_bindings[action] = event.duplicate()
	apply_bindings()
	save_settings()
	bindings_changed.emit()
	return true


func reset_binding(action: String) -> void:
	_bindings.erase(action)
	apply_bindings()
	save_settings()
	bindings_changed.emit()


func reset_all_bindings() -> void:
	_bindings.clear()
	apply_bindings()
	save_settings()
	bindings_changed.emit()


## Rewrite the InputMap from the defaults plus the player's overrides.
##
## Only the first keyboard/mouse event of each action is replaced; joypad
## events are left exactly as the project defines them, so rebinding a key
## never silently breaks a controller.
func apply_bindings() -> void:
	for action: String in BINDABLE:
		if not InputMap.has_action(action):
			continue
		var wanted := binding_for(action)
		if wanted == null:
			continue

		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey or event is InputEventMouseButton:
				InputMap.action_erase_event(action, event)
		InputMap.action_add_event(action, wanted.duplicate())


static func _same_event(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		var ka := a as InputEventKey
		var kb := b as InputEventKey
		return ka.physical_keycode == kb.physical_keycode \
			and ka.keycode == kb.keycode
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return (a as InputEventMouseButton).button_index \
			== (b as InputEventMouseButton).button_index
	return false


# ------------------------------------------------------------- save / load

func to_dict() -> Dictionary:
	var bindings: Dictionary = {}
	for action: String in _bindings:
		var event: InputEvent = _bindings[action]
		if event is InputEventKey:
			bindings[action] = {
				"type": "key",
				"physical": (event as InputEventKey).physical_keycode,
				"keycode": (event as InputEventKey).keycode,
			}
		elif event is InputEventMouseButton:
			bindings[action] = {
				"type": "mouse",
				"button": (event as InputEventMouseButton).button_index,
			}

	return {
		"version": VERSION,
		"fullscreen": fullscreen,
		"resolution_index": resolution_index,
		"vsync": vsync,
		"quality": quality,
		"fov": fov,
		"head_bob": head_bob,
		"mouse_sensitivity": mouse_sensitivity,
		"invert_y": invert_y,
		"volume_master": volume_master,
		"volume_music": volume_music,
		"volume_sfx": volume_sfx,
		"volume_ambience": volume_ambience,
		"show_damage_numbers": show_damage_numbers,
		"auto_restart": auto_restart,
		"bindings": bindings,
	}


func from_dict(data: Dictionary) -> void:
	fullscreen = bool(data.get("fullscreen", fullscreen))
	resolution_index = clampi(
		int(data.get("resolution_index", resolution_index)),
		0, RESOLUTIONS.size() - 1
	)
	vsync = bool(data.get("vsync", vsync))
	quality = clampi(int(data.get("quality", quality)), 0, 2)

	fov = clampf(float(data.get("fov", fov)), 60.0, 110.0)
	head_bob = bool(data.get("head_bob", head_bob))
	mouse_sensitivity = clampf(
		float(data.get("mouse_sensitivity", mouse_sensitivity)), 0.0002, 0.012
	)
	invert_y = bool(data.get("invert_y", invert_y))

	volume_master = clampf(float(data.get("volume_master", volume_master)), 0.0, 1.0)
	volume_music = clampf(float(data.get("volume_music", volume_music)), 0.0, 1.0)
	volume_sfx = clampf(float(data.get("volume_sfx", volume_sfx)), 0.0, 1.0)
	volume_ambience = clampf(
		float(data.get("volume_ambience", volume_ambience)), 0.0, 1.0
	)

	show_damage_numbers = bool(
		data.get("show_damage_numbers", show_damage_numbers)
	)
	auto_restart = bool(data.get("auto_restart", auto_restart))

	_bindings.clear()
	var bindings: Variant = data.get("bindings", {})
	if typeof(bindings) == TYPE_DICTIONARY:
		for key: Variant in (bindings as Dictionary):
			var action := String(key)
			if not BINDABLE.has(action):
				continue
			var entry: Variant = (bindings as Dictionary)[key]
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var event := _event_from_dict(entry)
			if event != null:
				_bindings[action] = event


static func _event_from_dict(data: Dictionary) -> InputEvent:
	match String(data.get("type", "")):
		"key":
			var key := InputEventKey.new()
			key.physical_keycode = int(data.get("physical", 0))
			key.keycode = int(data.get("keycode", 0))
			return key if key.physical_keycode != 0 or key.keycode != 0 else null
		"mouse":
			var button := InputEventMouseButton.new()
			button.button_index = int(data.get("button", 0))
			return button if button.button_index != 0 else null
		_:
			return null


func save_settings() -> bool:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Settings: cannot write %s" % PATH)
		return false
	file.store_string(JSON.stringify(to_dict(), "\t"))
	file.close()
	return true


func load_settings() -> bool:
	if not FileAccess.file_exists(PATH):
		return false
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return false
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Settings: %s is not valid JSON; using defaults" % PATH)
		return false
	from_dict(parsed)
	return true


## Back to the shipped defaults, bindings included.
func reset_to_defaults() -> void:
	fullscreen = false
	resolution_index = 1
	vsync = true
	quality = 2
	fov = 80.0
	head_bob = true
	mouse_sensitivity = 0.0022
	invert_y = false
	volume_master = 0.8
	volume_music = 0.6
	volume_sfx = 0.9
	volume_ambience = 0.7
	show_damage_numbers = true
	auto_restart = true
	_bindings.clear()
	apply_all()
	save_settings()
	bindings_changed.emit()
