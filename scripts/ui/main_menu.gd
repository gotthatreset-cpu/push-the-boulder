extends Control
## The main menu, and the game's actual entry point.
##
## Expected children (see main_menu.tscn):
##   Background        ColorRect
##   Layout            VBoxContainer   (buttons built here)
##   SettingsHost      VBoxContainer   (the settings page, hidden)
##
## The climb going on behind it is MenuBackdrop, which draws the game's sprite
## sheets without loading the world.

const WORLD_SCENE := "res://scenes/game/game.tscn"

var _layout: VBoxContainer
var _backdrop: MenuBackdrop
var _settings_host: VBoxContainer
var _settings: SettingsPanel
var _slots_host: VBoxContainer
var _slots: SaveSlotsPanel
var _continue_label: Label


func _ready() -> void:
	_backdrop = MenuBackdrop.new()
	_backdrop.name = "Backdrop"
	add_child(_backdrop)
	move_child(_backdrop, 1)  # over the plain Background, under everything else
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

	get_viewport().size_changed.connect(_layout_pages)
	Platform.safe_area_changed.connect(_on_safe_area_changed)
	_layout_pages()


func _exit_tree() -> void:
	if Platform.safe_area_changed.is_connected(_on_safe_area_changed):
		Platform.safe_area_changed.disconnect(_on_safe_area_changed)


func _on_safe_area_changed(_area: Rect2i) -> void:
	_layout_pages()


## Upright, the buttons are centred along the bottom, in reach of a thumb and
## clear of the scene above. In landscape they stay where the .tscn puts them.
func _layout_pages() -> void:
	# The lists sit right over the scene, so it dims to let them be read.
	_backdrop.modulate = Color.WHITE if _layout.visible else Color(0.3, 0.3, 0.34)
	var portrait := Platform.is_portrait()
	var view := get_viewport_rect().size
	if portrait:
		# Pinned by its bottom edge and left to grow upward. Measuring the
		# height to position it does not work on the first pass: the wrapped
		# subtitle has no width yet and claims to be a screen tall.
		var half := minf(view.x - 56.0, 440.0) * 0.5
		_layout.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_layout.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_layout.offset_left = -half
		_layout.offset_right = half
		_layout.offset_bottom = -Platform.inset_bottom() - 28.0
		_layout.offset_top = _layout.offset_bottom
	else:
		_layout.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		_layout.grow_vertical = Control.GROW_DIRECTION_BOTH
		_layout.offset_left = 110.0
		_layout.offset_right = 590.0
		_layout.offset_top = -230.0
		_layout.offset_bottom = 230.0
	for host: Control in [_settings_host, _slots_host]:
		Platform.fit(host, Vector2(820.0, 1060.0 if portrait else 660.0), 30.0)


# -------------------------------------------------------------------- pages

func _show_menu() -> void:
	_layout.visible = true
	_settings_host.visible = false
	_slots_host.visible = false
	_refresh_continue()
	_layout_pages()


func _show_settings() -> void:
	_layout.visible = false
	_settings_host.visible = true
	_slots_host.visible = false
	_layout_pages()


func _show_slots() -> void:
	_layout.visible = false
	_settings_host.visible = false
	_slots_host.visible = true
	_layout_pages()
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
		_layout.remove_child(child)
		child.queue_free()

	var title := Label.new()
	# At this size the name is wider than an upright phone, so it breaks.
	title.text = "PUSH THE\nBOULDER" if Platform.is_portrait() \
		else "PUSH THE BOULDER"
	title.add_theme_font_size_override("font_size", UiTheme.FONT_HUGE)
	title.add_theme_constant_override("line_spacing", -12)
	title.add_theme_color_override("font_color", UiTheme.TEXT)
	_layout.add_child(title)

	var subtitle := UiTheme.body(
		"It is a long way up, and the rock does not stay where you leave it."
	)
	subtitle.add_theme_font_size_override("font_size", UiTheme.FONT_LABEL)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_layout.add_child(subtitle)

	_layout.add_child(UiTheme.rule())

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
	# Apps on a phone are not meant to close themselves.
	if not Platform.is_handheld():
		_button("Quit", func() -> void: get_tree().quit())

	var credit := UiTheme.small("Sounds: CC0 recordings and synthesised effects.")
	credit.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_layout.add_child(credit)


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
	back.custom_minimum_size = Vector2(0.0, 50.0 if Platform.is_handheld() else 40.0)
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
		"Five separate climbs. Pick one to play it."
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
	back.custom_minimum_size = Vector2(0.0, 50.0 if Platform.is_handheld() else 40.0)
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
	button.custom_minimum_size = Vector2(0.0, 54.0 if Platform.is_handheld() else 46.0)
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
