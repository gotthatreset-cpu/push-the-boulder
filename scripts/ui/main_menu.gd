extends Control
## The main menu, and the game's actual entry point.
##
## Expected children (see main_menu.tscn):
##   Background        ColorRect
##   Layout            VBoxContainer   (buttons built here)
##   SettingsHost      VBoxContainer   (the settings page, hidden)
##
## The background is a slow drifting gradient rather than a render of the
## mountain: a menu that has to load and simulate the whole world before it
## will draw is a worse first impression than one that appears instantly.

const WORLD_SCENE := "res://scenes/game/game.tscn"

var _layout: VBoxContainer
var _settings_host: VBoxContainer
var _settings: SettingsPanel
var _slots_host: VBoxContainer
var _slots: SaveSlotsPanel
var _background: ColorRect
var _continue_label: Label
var _phase: float = 0.0


func _ready() -> void:
	_background = get_node_or_null("Background") as ColorRect
	_layout = get_node_or_null("Layout") as VBoxContainer
	_settings_host = get_node_or_null("SettingsHost") as VBoxContainer
	_slots_host = get_node_or_null("SlotsHost") as VBoxContainer
	if _layout == null or _settings_host == null or _slots_host == null:
		push_error("MainMenu expects 'Layout', 'SettingsHost' and 'SlotsHost'.")
		return

	# The menu is the first thing that runs, so it is where the cursor comes
	# back from whatever the last scene did with it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameState.ui_blocking = false
	get_tree().paused = false

	AudioManager.set_music_mood("calm")

	_build_menu()
	_build_settings()
	_build_slots()
	_show_menu()


func _process(delta: float) -> void:
	# A slow wash across the background, so the menu is not a still image.
	_phase += delta * 0.08
	if _background != null:
		_background.color = Color(0.05, 0.06, 0.09).lerp(
			Color(0.12, 0.10, 0.14), 0.5 + 0.5 * sin(_phase)
		)


# -------------------------------------------------------------------- pages

func _show_menu() -> void:
	_layout.visible = true
	_settings_host.visible = false
	_slots_host.visible = false
	_refresh_continue()


func _show_settings() -> void:
	_layout.visible = false
	_settings_host.visible = true
	_slots_host.visible = false


func _show_slots() -> void:
	_layout.visible = false
	_settings_host.visible = false
	_slots_host.visible = true
	if _slots != null:
		_slots.refresh()


## The Continue line says what you would be going back to, which is a better
## reason to press it than the word "Continue".
func _refresh_continue() -> void:
	if _continue_label == null:
		return
	if not SaveManager.has_save() and GameState.total_runs == 0:
		_continue_label.text = ""
		return
	_continue_label.text = "Save %d      %s      %s best      %s Grit" % [
		SaveManager.slot + 1,
		ZoneManager.zone_name(ZoneManager.index_at_height(GameState.best_height)),
		Num.format_height(GameState.best_height),
		Num.format(GameState.grit),
	]


func _build_menu() -> void:
	for child: Node in _layout.get_children():
		child.queue_free()

	var title := Label.new()
	title.text = "PUSH THE BOULDER"
	title.add_theme_font_size_override("font_size", UiTheme.FONT_HUGE)
	title.add_theme_color_override("font_color", UiTheme.TEXT)
	_layout.add_child(title)

	var subtitle := UiTheme.body(
		"It is a long way up, and the rock does not stay where you leave it."
	)
	subtitle.add_theme_font_size_override("font_size", UiTheme.FONT_LABEL)
	_layout.add_child(subtitle)

	var rule := UiTheme.rule()
	rule.custom_minimum_size = Vector2(430.0, 1.0)
	_layout.add_child(rule)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 18.0)
	_layout.add_child(spacer)

	var has_progress := SaveManager.has_save() or GameState.total_runs > 0
	if has_progress:
		_button("Continue", _start_game)
		_continue_label = UiTheme.small("")
		_continue_label.add_theme_color_override("font_color", UiTheme.GOOD)
		_layout.add_child(_continue_label)

	_button("Saves", _show_slots)
	_button("Settings", _show_settings)
	_button("Quit", func() -> void: get_tree().quit())

	_layout.add_child(UiTheme.small(
		"Sounds are CC0 where a recording was available, and synthesised in "
		+ "code otherwise - see docs/STAGE6.md."
	))


func _build_settings() -> void:
	for child: Node in _settings_host.get_children():
		child.queue_free()

	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.94, 0.91, 0.84))
	_settings_host.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_host.add_child(scroll)

	_settings = SettingsPanel.new()
	_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_settings)

	var back := Button.new()
	back.text = "Back"
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(0.0, 40.0)
	back.pressed.connect(func() -> void:
		AudioManager.click()
		_show_menu()
	)
	_settings_host.add_child(back)


func _build_slots() -> void:
	for child: Node in _slots_host.get_children():
		child.queue_free()

	_slots_host.add_child(UiTheme.title("Saves"))
	_slots_host.add_child(UiTheme.body(
		"Five separate climbs. Picking one loads it; your current one is saved first."
	))
	_slots_host.add_child(UiTheme.rule())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_slots_host.add_child(scroll)

	_slots = SaveSlotsPanel.new()
	_slots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots.slot_chosen.connect(_on_slot_chosen)
	scroll.add_child(_slots)

	var back := Button.new()
	back.text = "Back"
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(0.0, 40.0)
	back.pressed.connect(func() -> void:
		AudioManager.click()
		_show_menu()
	)
	_slots_host.add_child(back)


## Picking a slot in the main menu loads it and starts playing it. There is
## nothing in progress to save here, which is why save_current is false.
func _on_slot_chosen(index: int) -> void:
	SaveManager.use_slot(index, false)
	_build_menu()
	_start_game()


func _button(text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(420.0, 46.0)
	button.add_theme_font_size_override("font_size", 19)
	button.pressed.connect(func() -> void:
		AudioManager.click()
		action.call()
	)
	button.mouse_entered.connect(AudioManager.hover)
	_layout.add_child(button)


# ------------------------------------------------------------------- actions

func _start_game() -> void:
	get_tree().change_scene_to_file(WORLD_SCENE)


## NOTE: there is no "New game" button any more. Starting fresh is choosing an
## empty save on the Saves page, which is both clearer and safer - the old
## button deleted whatever you had, and the only thing standing between a
## player and losing fifteen hours was a dialog.
