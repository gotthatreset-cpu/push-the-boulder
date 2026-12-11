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
const CARD_MIN_WIDTH := 132.0
const CARD_HEIGHT := 70.0
## Height at the project's base 900-tall viewport.
const BAR_HEIGHT := CARD_HEIGHT + 14.0
## The viewport height these sizes were chosen against.
const BASE_VIEWPORT_HEIGHT := 900.0
## Past this the row stops growing. Four times is already a phone held
## upright; beyond that it would be eating the hill.
const MAX_SCALE := 4.0

var _scale: float = 1.0
## (label, font size at scale 1), so rescaling never compounds.
var _scaled_labels: Array[Dictionary] = []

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
	offset_top = -BAR_HEIGHT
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
	add_child(panel)

	_row = HBoxContainer.new()
	_row.name = "Row"
	_row.add_theme_constant_override("separation", 6)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_row)

	_build_cards()

	get_viewport().size_changed.connect(_apply_scale)
	_apply_scale()

	EventBus.upgrade_purchased.connect(_on_purchased)
	EventBus.stats_recomputed.connect(_refresh_all)
	_refresh_all()


## Grow the row on tall viewports.
##
## The project stretches canvas_items with aspect "expand" from a 1600x900
## base, so a portrait phone does not get a 900-tall logical viewport - it
## gets a ~3460-tall one. A fixed 84 px row is then 2% of the screen: a
## sliver about 20 physical pixels high with 3-pixel text, which is neither
## readable nor tappable. Scaling off the viewport height is what makes the
## row usable on a phone.
##
## The rest of the HUD has the same problem and is NOT fixed here; see
## docs/2D.md.
func _apply_scale() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	_scale = clampf(
		viewport.get_visible_rect().size.y / BASE_VIEWPORT_HEIGHT,
		1.0, MAX_SCALE
	)

	var height := BAR_HEIGHT * _scale
	custom_minimum_size = Vector2(0.0, height)
	offset_top = -height
	offset_bottom = 0.0

	for entry: Dictionary in _scaled_labels:
		var label := entry["label"] as Label
		if is_instance_valid(label):
			label.add_theme_font_size_override(
				"font_size", maxi(1, roundi(float(entry["size"]) * _scale))
			)
	for card: Dictionary in _cards:
		var button := card["button"] as Button
		if is_instance_valid(button):
			button.custom_minimum_size = Vector2(
				CARD_MIN_WIDTH, CARD_HEIGHT * _scale
			)

	bar_height_changed.emit(height)


## The row's height right now, which is not BAR_HEIGHT on a tall screen.
func current_height() -> float:
	return BAR_HEIGHT * _scale


func _exit_tree() -> void:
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
		button.custom_minimum_size = Vector2(CARD_MIN_WIDTH, CARD_HEIGHT)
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

		var tree_label := Label.new()
		tree_label.text = String(tree.get("name", tree_id)).to_upper()
		tree_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL - 2)
		tree_label.add_theme_color_override(
			"font_color", _tree_colour(tree)
		)
		tree_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(tree_label)

		var name_label := Label.new()
		name_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		name_label.add_theme_color_override("font_color", UiTheme.TEXT)
		name_label.clip_text = true
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(name_label)

		var cost_label := Label.new()
		cost_label.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(cost_label)

		# Remember each label with the size it was given, so _apply_scale can
		# recompute from the base every time instead of multiplying what is
		# already there and compounding on every resize.
		_scaled_labels.append({"label": tree_label, "size": UiTheme.FONT_SMALL - 2})
		_scaled_labels.append({"label": name_label, "size": UiTheme.FONT_SMALL})
		_scaled_labels.append({"label": cost_label, "size": UiTheme.FONT_SMALL})

		var card := {
			"tree_id": tree_id,
			"button": button,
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
	var name_label := card["name_label"] as Label
	var cost_label := card["cost_label"] as Label
	var button := card["button"] as Button

	var id := _next_upgrade_in(tree_id)
	card["upgrade_id"] = id
	_cards[index] = card

	if id.is_empty():
		# Either everything in the tree is bought, or the next row is locked
		# behind something. Say which - a dead button with no reason is the
		# worst of the three.
		var locked := _first_lock_reason(tree_id)
		name_label.text = "Maxed" if locked.is_empty() else "Locked"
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
	button.tooltip_text = "%s\n\nLevel %d of %d\nRight click to buy as many as you can afford." % [
		String(definition.get("desc", "")), level, maximum,
	]
	cost_label.text = "Lv %d  ·  %s" % [level, Num.format(UpgradeManager.cost_of(id), 0)]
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
