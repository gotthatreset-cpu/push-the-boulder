class_name UpgradeBar
extends Control
## The upgrade row along the bottom of the screen.
##
## The game pushes the rock by itself now, so the thing the player actually
## does is spend. That belongs on screen the whole time, not behind a shop
## key: one card per tree, showing the next upgrade in it, buyable while the
## climb is happening.
##
## It OWNS NO ECONOMY. Every cost, level, lock and purchase goes through
## UpgradeManager, which is the single writer. The shop screen still works and
## still shows whole trees; this is the fast path to the next sensible buy,
## not a replacement for it.
##
## Built in code rather than as a .tscn because the card count follows the
## data: five trees today, and a sixth in upgrades.json should not need a
## scene edited by hand.

## Emitted whenever the row changes height, so the HUD can keep whatever is
## pinned above it out of the way.
signal bar_height_changed(height: float)

## Left click buys one level. Right click spends down to nothing.
const CARD_HEIGHT := 78.0
## Upright, five cards share 500 units, so a name gets two lines to sit on
## rather than being cut off in the middle of a word.
const CARD_HEIGHT_PORTRAIT := 122.0
## The picture of what is for sale: down the left side, or in the corner when
## the screen is upright and there is no side to spare.
const PICTURE := 56.0
const PICTURE_PORTRAIT := 27.0
## Space above and below the cards.
const PADDING := 14.0

var _height: float = CARD_HEIGHT + PADDING
var _backing: StyleBoxFlat

var _cards: Array[Dictionary] = []
var _row: HBoxContainer
var _shown_grit: float = -1.0


func _ready() -> void:
	# Bottom strip, full width.
	#
	# set_anchors_AND_OFFSETS_preset, not set_anchors_preset. The latter
	# defaults to keep_offsets = false, which rewrites the offsets so the
	# control keeps the rect it has RIGHT NOW - and a freshly constructed
	# Control has a zero rect, so the anchors end up describing a 0-wide box
	# parked at y = -84, entirely off the top of the screen. It is invisible
	# rather than broken-looking, which is why it has to be measured.
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_top = -_height
	offset_bottom = 0.0
	# Only the cards take clicks; the gaps between them must not eat a click
	# meant for the game behind.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# TouchControls looks this up to keep its own bottom buttons clear.
	add_to_group("upgrade_bar")

	var panel := PanelContainer.new()
	panel.name = "Backing"
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(UiTheme.BACKDROP, 0.82)
	box.border_color = UiTheme.BORDER
	box.border_width_top = 1
	box.content_margin_left = 8.0
	box.content_margin_right = 8.0
	box.content_margin_top = 6.0
	box.content_margin_bottom = 6.0
	panel.add_theme_stylebox_override("panel", box)
	_backing = box
	add_child(panel)

	_row = HBoxContainer.new()
	_row.name = "Row"
	_row.add_theme_constant_override("separation", 6)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_row)

	_build_cards()

	get_viewport().size_changed.connect(_apply_layout)
	Platform.safe_area_changed.connect(_on_safe_area_changed)
	_apply_layout()

	EventBus.upgrade_purchased.connect(_on_purchased)
	EventBus.stats_recomputed.connect(_refresh_all)
	_refresh_all()


func _on_safe_area_changed(_area: Rect2i) -> void:
	_apply_layout()


## Size the row for the way the screen is held.
##
## The bottom inset is added UNDER the cards rather than shrinking them, so
## the dark strip still runs to the edge of the screen while nothing you tap
## sits beneath an iPhone's home indicator.
func _apply_layout() -> void:
	var portrait := Platform.is_portrait()
	var card := CARD_HEIGHT_PORTRAIT if portrait else CARD_HEIGHT
	var inset := float(Platform.inset_bottom())
	_height = card + PADDING + inset
	_backing.content_margin_bottom = PADDING * 0.5 + inset
	custom_minimum_size = Vector2(0.0, _height)
	offset_top = -_height
	offset_bottom = 0.0
	_row.add_theme_constant_override("separation", 4 if portrait else 6)

	for entry: Dictionary in _cards:
		(entry["button"] as Button).custom_minimum_size = Vector2(0.0, card)
		var column := entry["column"] as Control
		column.offset_left = 5.0 if portrait else PICTURE + 20.0
		var picture := entry["picture"] as Control
		var across := PICTURE_PORTRAIT if portrait else PICTURE
		picture.size = Vector2(across, across)
		picture.position = Vector2(5.0, 4.0) if portrait \
			else Vector2(11.0, (card - across) * 0.5)
		# Upright, the tree's name sits beside the picture instead of over it.
		(entry["beside"] as Control).custom_minimum_size = \
			Vector2(PICTURE_PORTRAIT - 1.0 if portrait else 0.0, 0.0)
		(entry["tree_label"] as Label).custom_minimum_size.y = \
			PICTURE_PORTRAIT - 1.0 if portrait else 0.0
		(entry["tree_label"] as Label).add_theme_font_size_override(
			"font_size", UiTheme.FONT_SMALL - (4 if portrait else 2))
		column.offset_right = -2.0 if portrait else -8.0
		for key: String in ["effect_label", "name_label", "cost_label"]:
			var label := entry[key] as Label
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if portrait \
				else TextServer.AUTOWRAP_OFF
			label.max_lines_visible = 2 if portrait and key != "name_label" else 1
			# A clipped label claims no height, so a wrapped one vanishes.
			label.clip_text = not portrait
	_refresh_all()
	bar_height_changed.emit(_height)


## The row's height right now, home indicator included.
func current_height() -> float:
	return _height


func _exit_tree() -> void:
	if Platform.safe_area_changed.is_connected(_on_safe_area_changed):
		Platform.safe_area_changed.disconnect(_on_safe_area_changed)
	if EventBus.upgrade_purchased.is_connected(_on_purchased):
		EventBus.upgrade_purchased.disconnect(_on_purchased)
	if EventBus.stats_recomputed.is_connected(_refresh_all):
		EventBus.stats_recomputed.disconnect(_refresh_all)


func _build_cards() -> void:
	for tree: Dictionary in UpgradeManager.trees:
		var tree_id := String(tree.get("id", ""))
		if tree_id.is_empty():
			continue

		var button := Button.new()
		button.name = "Card_" + tree_id
		button.custom_minimum_size = Vector2(0.0, CARD_HEIGHT)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		# Right click has to reach _gui_input, which it does not by default.
		button.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		button.tooltip_text = String(tree.get("blurb", ""))
		# The shared theme styles buttons for menus, where they sit on a
		# panel. On the dark strip they vanished into it and did not read as
		# clickable at all, so these cards get their own box, tinted with the
		# tree's colour so the row is scannable at a glance.
		_style_card(button, _tree_colour(tree))
		_row.add_child(button)

		# Labels sit on top of the button and must not swallow its clicks.
		var column := VBoxContainer.new()
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		column.offset_left = 8.0
		column.offset_right = -8.0
		column.offset_top = 5.0
		column.offset_bottom = -5.0
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		button.add_child(column)

		var picture := UpgradeIcons.image(null)
		button.add_child(picture)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 2)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(top)
		var beside := Control.new()
		beside.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(beside)

		var tree_label := Label.new()
		tree_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tree_label.clip_text = true
		tree_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tree_label.text = String(tree.get("name", tree_id)).to_upper()
		tree_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL - 2)
		tree_label.add_theme_color_override(
			"font_color", _tree_colour(tree)
		)
		tree_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(tree_label)

		# What the next level gives. This is the line people buy from, so it
		# is the bright one; the name only says which upgrade it was.
		var effect_label := Label.new()
		effect_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		effect_label.add_theme_color_override("font_color", UiTheme.TEXT)
		effect_label.add_theme_constant_override("line_spacing", -2)
		effect_label.clip_text = true
		effect_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(effect_label)

		var name_label := Label.new()
		name_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL - 3)
		name_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		name_label.add_theme_constant_override("line_spacing", -2)
		name_label.clip_text = true
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(name_label)

		var cost_label := Label.new()
		cost_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(cost_label)

		var card := {
			"tree_id": tree_id,
			"button": button,
			"column": column,
			"picture": picture,
			"beside": beside,
			"tree_label": tree_label,
			"effect_label": effect_label,
			"name_label": name_label,
			"cost_label": cost_label,
			"upgrade_id": "",
		}
		_cards.append(card)
		var index := _cards.size() - 1
		button.gui_input.connect(_on_card_input.bind(index))


## A card's four states. Godot will not inherit one stylebox into the others,
## so every state has to be given explicitly or the unset ones fall back to
## the theme's menu button and the card changes shape on hover.
func _style_card(button: Button, accent: Color) -> void:
	var states := {
		"normal": [UiTheme.PANEL, accent.darkened(0.55)],
		"hover": [UiTheme.PANEL_RAISED, accent],
		"pressed": [accent.darkened(0.7), accent.lightened(0.2)],
		"disabled": [UiTheme.BACKDROP, UiTheme.BORDER.darkened(0.3)],
		"focus": [UiTheme.PANEL, accent.darkened(0.55)],
	}
	for state: String in states:
		var pair: Array = states[state]
		var box := StyleBoxFlat.new()
		box.bg_color = pair[0]
		box.border_color = pair[1]
		box.set_border_width_all(1)
		# A thicker edge on the left only: it reads as a colour key for the
		# tree without boxing every card in a bright outline.
		box.border_width_left = 3
		box.set_corner_radius_all(UiTheme.CORNER)
		box.content_margin_left = 0.0
		box.content_margin_right = 0.0
		box.content_margin_top = 0.0
		box.content_margin_bottom = 0.0
		button.add_theme_stylebox_override(state, box)


## Not static: an autoload cannot be reached from a static function.
func _tree_colour(tree: Dictionary) -> Color:
	var raw := String(tree.get("colour", ""))
	if raw.is_empty() or not Color.html_is_valid(raw):
		return UiTheme.ACCENT
	return Color.html(raw)


func _process(_delta: float) -> void:
	# Affordability is the only thing that changes without a signal, because
	# grit accrues continuously. Repaint only when the number actually moves.
	if is_equal_approx(_shown_grit, GameState.grit):
		return
	_shown_grit = GameState.grit
	for i in _cards.size():
		_refresh_affordability(i)


func _on_purchased(_id: String, _level: int) -> void:
	_refresh_all()


func _refresh_all() -> void:
	for i in _cards.size():
		_refresh_card(i)
	_shown_grit = -1.0


## The next thing worth buying in a tree: the cheapest unlocked level that is
## not already maxed. Cheapest rather than first, so a tree whose early rows
## are finished does not look stuck.
func _next_upgrade_in(tree_id: String) -> String:
	var best := ""
	var best_cost := INF
	for definition: Dictionary in UpgradeManager.upgrades_in_tree(tree_id):
		var id := String(definition.get("id", ""))
		if id.is_empty() or UpgradeManager.is_maxed(id):
			continue
		if not UpgradeManager.is_unlocked(id):
			continue
		var cost := UpgradeManager.cost_of(id)
		if cost < best_cost:
			best_cost = cost
			best = id
	return best


func _refresh_card(index: int) -> void:
	var card := _cards[index]
	var tree_id := String(card["tree_id"])
	var effect_label := card["effect_label"] as Label
	var name_label := card["name_label"] as Label
	var cost_label := card["cost_label"] as Label
	var button := card["button"] as Button

	var id := _next_upgrade_in(tree_id)
	card["upgrade_id"] = id
	_cards[index] = card

	(card["picture"] as TextureRect).texture = UpgradeIcons.of(id) \
		if not id.is_empty() else UpgradeIcons.of_tab(tree_id)
	(card["picture"] as CanvasItem).modulate = \
		Color(0.4, 0.4, 0.45) if id.is_empty() else Color.WHITE

	if id.is_empty():
		# Either everything in the tree is bought, or the next row is locked
		# behind something. Say which - a dead button with no reason is the
		# worst of the three.
		var locked := _first_lock_reason(tree_id)
		effect_label.text = "All bought" if locked.is_empty() else "Locked"
		name_label.text = " "
		cost_label.text = "-" if locked.is_empty() else locked
		cost_label.add_theme_color_override("font_color", UiTheme.TEXT_FAINT)
		button.disabled = true
		button.tooltip_text = locked
		return

	var definition := UpgradeManager.definition(id)
	var level := UpgradeManager.level_of(id)
	var maximum := UpgradeManager.max_level_of(id)
	name_label.text = String(definition.get("name", id))
	button.disabled = false
	var gains := UpgradeManager.next_level_gains(id)
	effect_label.text = String(gains[0]["short"]) if not gains.is_empty() \
		else "nothing more"
	var told: Array[String] = []
	for gain: Dictionary in gains:
		told.append("%s\n%s" % [gain["gives"], gain["means"]])
	button.tooltip_text = "%s\n\nLevel %d of %d\nRight click to buy as many as you can afford." % [
		"\n\n".join(told), level, maximum,
	]
	cost_label.text = "%s Grit" % Num.format(UpgradeManager.cost_of(id), 0)
	_refresh_affordability(index)


func _first_lock_reason(tree_id: String) -> String:
	for definition: Dictionary in UpgradeManager.upgrades_in_tree(tree_id):
		var id := String(definition.get("id", ""))
		if id.is_empty() or UpgradeManager.is_maxed(id):
			continue
		var reason := UpgradeManager.lock_reason(id)
		if not reason.is_empty():
			return reason
	return ""


func _refresh_affordability(index: int) -> void:
	var card := _cards[index]
	var id := String(card["upgrade_id"])
	if id.is_empty():
		return
	var cost_label := card["cost_label"] as Label
	var affordable := UpgradeManager.can_buy(id)
	cost_label.add_theme_color_override(
		"font_color", UiTheme.GOOD if affordable else UiTheme.TEXT_DIM
	)
	(card["button"] as Button).modulate.a = 1.0 if affordable else 0.72


func _on_card_input(event: InputEvent, index: int) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	var id := String(_cards[index]["upgrade_id"])
	if id.is_empty():
		return

	if click.button_index == MOUSE_BUTTON_RIGHT:
		var bought := UpgradeManager.buy_many(id)
		if bought > 0:
			accept_event()
		return
	if click.button_index == MOUSE_BUTTON_LEFT:
		if UpgradeManager.buy(id):
			accept_event()
