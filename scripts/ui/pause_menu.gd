extends CanvasLayer
## The pause menu. Esc opens it, Esc closes it.
##
## Built in code except for the dim and the panel frame, like the shop. Two
## pages: the menu itself and the settings panel, which is the same
## SettingsPanel the main menu uses.
##
## WHY IT DOES NOT FIGHT THE SHOP
##
## Both pause the tree and both claim the mouse, so whichever is open refuses
## to let the other in: GameState.ui_blocking is the flag, and the shop closes
## on Esc before this would ever see it (the shop sits on a higher layer and
## marks the input handled). The one case that needs care is unpausing - only
## the thing that paused may unpause, which is why close() checks that nothing
## else is still blocking before it lets the game run again.

const ACTION_PAUSE := "pause"

var _dim: ColorRect
var _panel: PanelContainer
var _menu_page: VBoxContainer
var _settings_page: VBoxContainer
var _settings: SettingsPanel
var _slots_page: VBoxContainer
var _slots: SaveSlotsPanel

var _open: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 8  # above the shop, so Esc here wins once it is open

	_dim = get_node_or_null("Dim") as ColorRect
	_panel = get_node_or_null("Panel") as PanelContainer
	if _panel == null:
		push_error("PauseMenu expects a 'Panel' PanelContainer.")
		return

	var layout := _panel.get_node_or_null("Layout") as VBoxContainer
	if layout == null:
		push_error("PauseMenu expects 'Panel/Layout'.")
		return

	UiTheme.apply_to(self)
	_build_menu_page(layout)
	_build_settings_page(layout)
	_build_slots_page(layout)
	_show_menu()
	get_viewport().size_changed.connect(_layout_panel)
	Platform.safe_area_changed.connect(_on_safe_area_changed)
	visible = false


func _exit_tree() -> void:
	if Platform.safe_area_changed.is_connected(_on_safe_area_changed):
		Platform.safe_area_changed.disconnect(_on_safe_area_changed)


func _on_safe_area_changed(_area: Rect2i) -> void:
	_layout_panel()


## The button list is only as tall as its buttons; the scrolling pages take
## whatever the screen can give them.
func _layout_panel() -> void:
	var portrait := Platform.is_portrait()
	var tall := _panel.get_combined_minimum_size().y if _menu_page.visible \
		else (1000.0 if portrait else 680.0)
	Platform.fit(_panel, Vector2(560.0 if _menu_page.visible else 880.0, tall))


# ------------------------------------------------------------------ open/close

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(ACTION_PAUSE):
		return
	# While the settings panel is waiting for a key, Esc belongs to it.
	if _open and _settings != null and _settings.is_capturing():
		return
	# If something else already owns the screen - the shop - Esc is its way
	# out, so leave the event alone rather than swallowing it and trapping the
	# player in a menu neither of us will close.
	if not _open and GameState.ui_blocking:
		return
	get_viewport().set_input_as_handled()
	if _open:
		if _settings_page.visible:
			_show_menu()
		else:
			close()
	else:
		open()


func open() -> void:
	if _open or GameState.ui_blocking or GameState.cutscene:
		return  # the shop has it, or a hero does
	_open = true
	visible = true
	_show_menu()
	GameState.ui_blocking = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	AudioManager.click()

	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.97, 0.97)
	_panel.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.16)
	tween.tween_property(_panel, "modulate:a", 1.0, 0.14)
	if _dim != null:
		_dim.modulate.a = 0.0
		tween.tween_property(_dim, "modulate:a", 1.0, 0.14)


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	GameState.ui_blocking = false
	get_tree().paused = false
	AudioManager.click()


func is_open() -> bool:
	return _open


# -------------------------------------------------------------------- pages

func _show_menu() -> void:
	_menu_page.visible = true
	_settings_page.visible = false
	_slots_page.visible = false
	_layout_panel()


func _show_settings() -> void:
	_menu_page.visible = false
	_settings_page.visible = true
	_slots_page.visible = false
	_layout_panel()


func _show_slots() -> void:
	_menu_page.visible = false
	_settings_page.visible = false
	_slots_page.visible = true
	_layout_panel()
	if _slots != null:
		_slots.refresh()


func _build_menu_page(layout: VBoxContainer) -> void:
	_menu_page = VBoxContainer.new()
	_menu_page.name = "MenuPage"
	_menu_page.add_theme_constant_override("separation", 10)
	layout.add_child(_menu_page)

	var title := Label.new()
	title.text = "Paused"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.94, 0.91, 0.84))
	_menu_page.add_child(title)

	var where := Label.new()
	where.add_theme_font_size_override("font_size", 15)
	where.add_theme_color_override("font_color", Color(0.66, 0.65, 0.62))
	_menu_page.add_child(where)
	# Filled on open rather than once, so it is current.
	_menu_page.visibility_changed.connect(func() -> void:
		if _menu_page.visible:
			where.text = "%s     %s     %s Grit" % [
				ZoneManager.zone_name(ZoneManager.current_index),
				Num.format_height(GameState.altitude()),
				Num.format(GameState.grit),
			]
	)

	_button(_menu_page, "Resume", close)
	_button(_menu_page, "Upgrades", func() -> void:
		close()
		# The shop needs the game unpaused before it pauses it itself.
		var shop := get_tree().get_first_node_in_group("shop")
		if shop != null:
			shop.open()
	)
	_button(_menu_page, "Settings", _show_settings)
	_button(_menu_page, "Saves", _show_slots)
	_button(_menu_page, "Save and quit to menu", func() -> void:
		SaveManager.save_game()
		get_tree().paused = false
		GameState.ui_blocking = false
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	)
	# Phones have no desktop, and apps there are not meant to close themselves.
	if not Platform.is_handheld():
		_button(_menu_page, "Save and quit to desktop", func() -> void:
			SaveManager.save_game()
			get_tree().quit()
		)


func _build_settings_page(layout: VBoxContainer) -> void:
	_settings_page = VBoxContainer.new()
	_settings_page.name = "SettingsPage"
	_settings_page.add_theme_constant_override("separation", 8)
	_settings_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_settings_page)

	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.94, 0.91, 0.84))
	_settings_page.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_page.add_child(scroll)

	_settings = SettingsPanel.new()
	_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_settings)

	_button(_settings_page, "Back", _show_menu)


func _build_slots_page(layout: VBoxContainer) -> void:
	_slots_page = VBoxContainer.new()
	_slots_page.name = "SlotsPage"
	_slots_page.add_theme_constant_override("separation", 8)
	_slots_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_slots_page)

	_slots_page.add_child(UiTheme.title("Saves"))
	_slots_page.add_child(UiTheme.body(
		"Switching saves writes this one to disk first."
	))
	_slots_page.add_child(UiTheme.rule())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_slots_page.add_child(scroll)

	_slots = SaveSlotsPanel.new()
	_slots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots.slot_chosen.connect(_on_slot_chosen)
	scroll.add_child(_slots)

	_button(_slots_page, "Back", _show_menu)


## Switching saves mid-game saves the current one first, then restarts the run
## so the world is rebuilt for whatever was just loaded - the boulder, the
## camp and the zone all come from the save, and leaving the old run going
## would mix two games together.
func _on_slot_chosen(index: int) -> void:
	if index == SaveManager.slot:
		_show_menu()
		return
	SaveManager.use_slot(index)
	var controller := get_tree().get_first_node_in_group("run_controller")
	if controller != null:
		controller.begin_run()
	_show_menu()
	close()


func _button(parent: Node, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0.0, 50.0 if Platform.is_handheld() else 40.0)
	button.pressed.connect(func() -> void:
		AudioManager.click()
		action.call()
	)
	button.mouse_entered.connect(AudioManager.hover)
	parent.add_child(button)
