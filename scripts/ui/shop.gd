extends CanvasLayer
## The upgrade shop. Opens on Tab, pauses the game, and lists the four trees.
##
## Expected children (names matter):
##   Dim                     ColorRect covering the screen
##   Panel                   PanelContainer
##     Layout               VBoxContainer
##       Header             HBoxContainer
##         Title            Label
##         Grit             Label
##         Close            Button
##       Tabs               HFlowContainer  (buttons generated here)
##       Blurb              Label
##       Scroll             ScrollContainer
##         Rows             VBoxContainer   (rows generated here)
##       Footer             Label
##
## WHY ROWS ARE BUILT ONCE
##
## All 44 upgrade rows are created at boot and then shown or hidden by tree,
## rather than created and freed on every tab change. Rebuilding Control nodes
## is the expensive part; toggling `visible` is nearly free. It also means a row
## keeps its scroll position and its tooltip across a purchase.
##
## There are two refresh paths, deliberately:
##   _rebuild()             full - re-reads levels, costs and stat previews.
##                          Runs on open, on purchase, and on tab change.
##   _refresh_affordable()  cheap - only the Buy button's enabled state and the
##                          cost colour. Runs every frame while open.
## preview_next_level() speculatively applies and unwinds a level, so it is far
## too expensive to call 44 times a frame; keeping it out of the per-frame path
## is the whole reason for the split.

## The two tabs that are not upgrade trees. They share the tab strip and the
## scroll area but build their own rows, because a prestige and a boulder are
## choices rather than things you buy levels of.
const TAB_POWERS := "@powers"
const TAB_LEGEND := "@legend"
const TAB_BOULDERS := "@boulders"
const TAB_COSMETICS := "@cosmetics"
const TAB_ACHIEVEMENTS := "@achievements"
const TAB_STATS := "@stats"

## Every tab that builds its own rows instead of filtering the upgrade list.
const SPECIAL_TABS: Array[String] = [
	TAB_POWERS, TAB_BOULDERS, TAB_COSMETICS, TAB_LEGEND, TAB_ACHIEVEMENTS, TAB_STATS,
]

const COLOUR_STARDUST := Color(0.80, 0.74, 1.0)

const ROW_META := "upgrade_id"

const COLOUR_AFFORD := Color(0.84, 0.92, 0.78)
const COLOUR_TOO_DEAR := Color(0.85, 0.52, 0.45)
const COLOUR_LOCKED := Color(0.55, 0.55, 0.58)
const COLOUR_MAXED := Color(0.62, 0.78, 0.95)
const COLOUR_DIM := Color(0.68, 0.66, 0.63)
## What an upgrade gives, and what that means.
const COLOUR_GIVES := Color(0.66, 0.95, 0.62)
const COLOUR_MEANS := Color(0.88, 0.87, 0.84)

var _dim: ColorRect
var _panel: PanelContainer
var _title: Label
var _grit_label: Label
var _tabs: HFlowContainer
var _blurb: Label
var _rows_box: VBoxContainer
var _footer: Label

var _current_tree: String = ""
var _tab_buttons: Dictionary = {}  # tree id -> Button
var _tab_dots: Dictionary = {}  # tree id -> the dot that says "you can buy here"
var _dots_wait: float = 0.0
var _mirror: LookMirror = null
var _rows: Dictionary = {}  # upgrade id -> Dictionary of controls
var _shown_grit: float = -1.0
var _shown_stardust: int = -1
var _open: bool = false


func _ready() -> void:
	# Must keep running while the tree is paused, or the shop freezes itself
	# the moment it opens.
	process_mode = Node.PROCESS_MODE_ALWAYS

	_dim = get_node_or_null("Dim") as ColorRect
	_panel = get_node_or_null("Panel") as PanelContainer
	_title = get_node_or_null("Panel/Layout/Header/Title") as Label
	_grit_label = get_node_or_null("Panel/Layout/Header/Grit") as Label
	_tabs = get_node_or_null("Panel/Layout/Tabs") as HFlowContainer
	_blurb = get_node_or_null("Panel/Layout/Blurb") as Label
	_rows_box = get_node_or_null("Panel/Layout/Scroll/Rows") as VBoxContainer
	_footer = get_node_or_null("Panel/Layout/Footer") as Label

	if _rows_box == null or _tabs == null:
		push_error("Shop: scene is missing 'Panel/Layout/Tabs' or 'Panel/Layout/Scroll/Rows'.")
		return

	if _footer != null:
		_footer.visible = not Platform.is_handheld()
		_footer.text = "Tab or Esc to close    -    shift-click to buy as many levels as you can afford"

	if _panel != null:
		# Scale from the middle, not the top-left corner, or the open tween
		# slides the panel sideways as it grows.
		_panel.pivot_offset = _panel.size * 0.5
		_panel.resized.connect(func() -> void:
			_panel.pivot_offset = _panel.size * 0.5
		)

	# The only way out on a phone, which has neither of the keys in the footer.
	var close_button := get_node_or_null("Panel/Layout/Header/Close") as Button
	if close_button != null:
		close_button.pressed.connect(close)

	get_viewport().size_changed.connect(_layout_panel)
	Platform.safe_area_changed.connect(_on_safe_area_changed)

	# The pause menu opens the shop by group rather than by path.
	add_to_group("shop")

	# Over the list and not in it, so that he is still there to be looked at
	# with the hats scrolled into view.
	_mirror = LookMirror.new()
	_mirror.visible = false
	var scroll := _rows_box.get_parent()
	scroll.add_sibling(_mirror)
	scroll.get_parent().move_child(_mirror, scroll.get_index())

	UiTheme.apply_to(self)
	_build_tabs()
	_build_rows()
	_layout_panel()

	EventBus.upgrade_purchased.connect(_on_upgrade_purchased)
	visible = false


func _exit_tree() -> void:
	if Platform.safe_area_changed.is_connected(_on_safe_area_changed):
		Platform.safe_area_changed.disconnect(_on_safe_area_changed)
	if EventBus.upgrade_purchased.is_connected(_on_upgrade_purchased):
		EventBus.upgrade_purchased.disconnect(_on_upgrade_purchased)


# ------------------------------------------------------------------ open/close

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_shop"):
		toggle()
		get_viewport().set_input_as_handled()
	elif _open and event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	if _open or GameState.cutscene:
		return
	_open = true
	visible = true
	# Order matters: claim the mouse BEFORE pausing, so the player script's
	# self-healing capture check cannot run in between and fight us for it.
	GameState.ui_blocking = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_rebuild()
	_fade(1.0)


func close() -> void:
	if not _open:
		return
	_open = false
	get_tree().paused = false
	GameState.ui_blocking = false
	# The player re-captures the cursor itself on its next _process tick.
	visible = false


func is_open() -> bool:
	return _open


## A small scale-and-fade so the panel arrives rather than appearing.
func _fade(_to: float) -> void:
	if _panel == null:
		return
	_panel.scale = Vector2(0.97, 0.97)
	_panel.modulate.a = 0.0
	if _dim != null:
		_dim.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.16)
	tween.tween_property(_panel, "modulate:a", 1.0, 0.14)
	if _dim != null:
		tween.tween_property(_dim, "modulate:a", 1.0, 0.14)


func _on_safe_area_changed(_area: Rect2i) -> void:
	_layout_panel()


## Fit the panel and everything in it with a fixed width to the screen.
func _layout_panel() -> void:
	var portrait := Platform.is_portrait()
	if _title != null:
		_title.add_theme_font_size_override("font_size", 23 if portrait else 30)
	if _grit_label != null:
		_grit_label.add_theme_font_size_override("font_size", 17 if portrait else 26)
	_tabs.add_theme_constant_override("h_separation", 5 if portrait else 8)
	_mirror.custom_minimum_size.y = 200.0 if portrait else 170.0
	for id: String in _tab_buttons:
		var tab := _tab_buttons[id] as Button
		# Six to a line on an upright phone, all eleven on one line otherwise.
		tab.custom_minimum_size = Vector2(62.0 if portrait else 112.0, 58.0 if portrait else 64.0)
		tab.add_theme_font_size_override("font_size", 11 if portrait else 14)
		tab.add_theme_constant_override("icon_max_width", 28 if portrait else 34)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var box := tab.get_theme_stylebox(state)
			box.content_margin_left = 1.0 if portrait else 5.0
			box.content_margin_right = box.content_margin_left
	for id: String in _rows:
		(_rows[id]["right"] as Control).custom_minimum_size.x = 100.0 if portrait else 170.0
		(_rows[id]["columns"] as Control).add_theme_constant_override(
			"separation", 10 if portrait else 16)
		(_rows[id]["bar"] as Control).custom_minimum_size.x = 110.0 if portrait else 240.0
		(_rows[id]["plate"] as Control).custom_minimum_size = \
			Vector2.ONE * (50.0 if portrait else 76.0)
		# The joke about it is the first thing to go when there is no room.
		(_rows[id]["desc"] as Control).visible = not portrait
	Platform.fit(_panel, Vector2(1450.0, 1060.0 if portrait else 716.0))
	if _open:
		_rebuild()


## Width of a right-hand column: what it asks for, or what a phone can spare.
func _side_width(wanted: float) -> float:
	return minf(wanted, 124.0) if Platform.is_portrait() else wanted


# ---------------------------------------------------------------------- build

func _build_tabs() -> void:
	for child: Node in _tabs.get_children():
		child.queue_free()
	_tab_buttons.clear()
	_tab_dots.clear()

	for tree_data: Dictionary in UpgradeManager.trees:
		_add_tab(
			String(tree_data.get("id", "")),
			String(tree_data.get("name", "")),
			_tree_colour(tree_data)
		)

	_add_tab(TAB_POWERS, "Powers", Color(0.95, 0.46, 0.40))
	_add_tab(TAB_BOULDERS, "Boulder", Color(0.76, 0.74, 0.70))
	_add_tab(TAB_COSMETICS, "Looks", COLOUR_STARDUST)
	_add_tab(TAB_LEGEND, "Legend", Color(1.0, 0.86, 0.52))
	_add_tab(TAB_ACHIEVEMENTS, "Deeds", Color(0.74, 0.86, 0.66))
	_add_tab(TAB_STATS, "Stats", Color(0.70, 0.78, 0.88))

	if not UpgradeManager.trees.is_empty():
		_current_tree = String(UpgradeManager.trees[0].get("id", ""))


func _add_tab(id: String, label: String, accent: Color) -> void:
	var button := Button.new()
	button.text = label
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.icon = UpgradeIcons.of_tab(id)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	button.add_theme_constant_override("h_separation", 1)
	button.add_theme_color_override("font_pressed_color", accent)
	button.add_theme_color_override("font_hover_color", accent)
	button.pressed.connect(_select_tree.bind(id))
	# Stretch to fill the line, and give up the theme's wide side margins so
	# four fit across an upright phone.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var source := "hover" if state == "hover_pressed" else state
		var box := UiTheme.theme.get_stylebox(source, "Button").duplicate()
		box.content_margin_left = 5.0
		box.content_margin_right = 5.0
		box.content_margin_top = 4.0
		box.content_margin_bottom = 3.0
		button.add_theme_stylebox_override(state, box)
	_tabs.add_child(button)
	_tab_dots[id] = _make_dot(button)
	_tab_buttons[id] = button


## The round spot in a tab's corner that says something in there can be bought.
func _make_dot(button: Button) -> Control:
	var dot := Panel.new()
	var box := StyleBoxFlat.new()
	box.bg_color = COLOUR_GIVES
	box.border_color = Color(0.06, 0.06, 0.08)
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	dot.add_theme_stylebox_override("panel", box)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	dot.offset_left = -15.0
	dot.offset_right = -4.0
	dot.offset_top = 4.0
	dot.offset_bottom = 15.0
	dot.visible = false
	button.add_child(dot)
	return dot


func _refresh_dots() -> void:
	for tree_data: Dictionary in UpgradeManager.trees:
		var tree_id := String(tree_data.get("id", ""))
		if not _tab_dots.has(tree_id):
			continue
		var any := false
		for up: Dictionary in UpgradeManager.upgrades_in_tree(tree_id):
			if UpgradeManager.can_buy(String(up["id"])):
				any = true
				break
		(_tab_dots[tree_id] as Control).visible = any


func _tree_colour(tree_data: Dictionary) -> Color:
	var hex := String(tree_data.get("colour", ""))
	if hex.is_valid_html_color():
		return Color(hex)
	return Color.WHITE


func _build_rows() -> void:
	for child: Node in _rows_box.get_children():
		child.queue_free()
	_rows.clear()

	for tree_data: Dictionary in UpgradeManager.trees:
		var tree_id := String(tree_data.get("id", ""))
		var accent := _tree_colour(tree_data)
		for up: Dictionary in UpgradeManager.upgrades_in_tree(tree_id):
			_rows_box.add_child(_make_row(up, accent))


## One upgrade row. Returns the outer node; the parts that need updating are
## stashed in _rows[id] so refreshes never have to walk the tree.
func _make_row(up: Dictionary, accent: Color) -> Control:
	var id := String(up["id"])

	var frame := PanelContainer.new()
	frame.name = "Row_%s" % id
	frame.add_theme_stylebox_override("panel", _row_style(accent))

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	frame.add_child(columns)

	var plate := UpgradeIcons.plate(UpgradeIcons.of(id), accent, 76.0)
	columns.add_child(plate)

	# --- left: name, description, effect preview ---
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 2)
	columns.add_child(left)

	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	left.add_child(heading)

	var name_label := Label.new()
	name_label.text = String(up["name"])
	name_label.add_theme_font_size_override("font_size", 19)
	name_label.add_theme_color_override("font_color", accent)
	heading.add_child(name_label)

	var level_label := Label.new()
	level_label.add_theme_font_size_override("font_size", 15)
	level_label.add_theme_color_override("font_color", COLOUR_DIM)
	heading.add_child(level_label)

	var bar := _thin_bar(accent)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(bar)

	# What it gives comes first and brightest. The joke about it comes last.
	var effect := _row_label(left, 18, COLOUR_GIVES)
	var means := _row_label(left, 14, COLOUR_MEANS)
	var measure := _row_label(left, 14, COLOUR_DIM)
	var desc := _row_label(left, 12, COLOUR_LOCKED)
	desc.text = String(up["desc"])

	# --- right: cost and the button ---
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(_side_width(170.0), 0.0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", 4)
	columns.add_child(right)

	var cost := Label.new()
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cost.add_theme_font_size_override("font_size", 16)
	right.add_child(cost)

	var eta := Label.new()
	eta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	eta.add_theme_font_size_override("font_size", 12)
	eta.add_theme_color_override("font_color", COLOUR_DIM)
	right.add_child(eta)

	var buy := Button.new()
	buy.text = "Buy"
	buy.focus_mode = Control.FOCUS_NONE
	buy.custom_minimum_size = Vector2(0.0, 38.0)
	_make_inviting(buy, accent)
	buy.pressed.connect(_on_buy_pressed.bind(id))
	right.add_child(buy)

	_rows[id] = {
		"frame": frame,
		"plate": plate,
		"columns": columns,
		"bar": bar,
		"desc": desc,
		"level": level_label,
		"effect": effect,
		"means": means,
		"measure": measure,
		"cost": cost,
		"eta": eta,
		"buy": buy,
		"right": right,
		"tree": String(up["tree"]),
	}
	return frame


## A thin bar for how far along something is, from 0 to 1.
func _thin_bar(colour: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	bar.custom_minimum_size = Vector2(24.0, 6.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part: Array in [["background", Color(1.0, 1.0, 1.0, 0.08)], ["fill", colour]]:
		var box := StyleBoxFlat.new()
		box.bg_color = part[1]
		box.set_corner_radius_all(3)
		bar.add_theme_stylebox_override(part[0], box)
	return bar


## A button that looks like something to press: filled with its own colour,
## until it is disabled, when it goes back to being an outline.
func _make_inviting(button: Button, colour: Color) -> void:
	for state: Array in [
		["normal", colour.darkened(0.42)], ["hover", colour.darkened(0.22)],
		["pressed", colour.darkened(0.58)],
	]:
		var box := StyleBoxFlat.new()
		box.bg_color = state[1]
		box.border_color = colour.lightened(0.10)
		box.set_border_width_all(1)
		box.border_width_bottom = 3
		box.set_corner_radius_all(6)
		box.content_margin_left = 8.0
		box.content_margin_right = 8.0
		box.content_margin_top = 5.0
		box.content_margin_bottom = 5.0
		button.add_theme_stylebox_override(state[0], box)
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)


func _row_label(parent: Control, size: int, colour: Color) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	parent.add_child(label)
	return label


func _row_style(accent: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.10, 0.12, 0.85)
	style.border_color = Color(accent.r, accent.g, accent.b, 0.35)
	style.border_width_left = 3
	style.set_corner_radius_all(4)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


# --------------------------------------------------------------------- refresh

func _select_tree(tree_id: String) -> void:
	_mirror.trying = {}
	_current_tree = tree_id
	_rebuild()


func _on_upgrade_purchased(_id: String, _level: int) -> void:
	# A purchase can unlock a prerequisite elsewhere in the tree, so this is a
	# full rebuild rather than a touch-up of the one row.
	_rebuild()


func _rebuild() -> void:
	if _rows_box == null:
		return

	for tree_id: String in _tab_buttons:
		var button: Button = _tab_buttons[tree_id]
		button.button_pressed = tree_id == _current_tree

	_refresh_dots()
	_mirror.visible = _current_tree == TAB_COSMETICS
	# The special tabs replace the row list entirely rather than filtering it.
	_clear_panel()
	if SPECIAL_TABS.has(_current_tree):
		for id: String in _rows:
			(_rows[id]["frame"] as Control).visible = false
		match _current_tree:
			TAB_LEGEND:
				_build_legend_panel()
			TAB_POWERS:
				_build_powers_panel()
			TAB_BOULDERS:
				_build_boulder_panel()
			TAB_COSMETICS:
				_build_cosmetics_panel()
			TAB_ACHIEVEMENTS:
				_build_achievements_panel()
			TAB_STATS:
				_build_stats_panel()
		_refresh_grit(true)
		return

	if _blurb != null:
		_blurb.text = ""
		for tree_data: Dictionary in UpgradeManager.trees:
			if String(tree_data.get("id", "")) == _current_tree:
				_blurb.text = String(tree_data.get("blurb", ""))

	if _title != null:
		_title.text = "Upgrades"

	for id: String in _rows:
		var row: Dictionary = _rows[id]
		var frame: Control = row["frame"]
		var visible_here: bool = String(row["tree"]) == _current_tree
		frame.visible = visible_here
		if visible_here:
			_refresh_row(id, row)

	_refresh_grit(true)
	_refresh_affordable()


## Rows for the Legend and Boulder tabs are built fresh each time the tab is
## opened, unlike the 49 upgrade rows. There are only a handful of them and
## their contents change with every prestige and unlock, so caching them would
## be more bookkeeping than it saves.
func _clear_panel() -> void:
	for child: Node in _rows_box.get_children():
		if child.name.begins_with("Panel_"):
			_rows_box.remove_child(child)
			child.queue_free()


func _panel_row(accent: Color) -> VBoxContainer:
	var frame := PanelContainer.new()
	frame.name = "Panel_%d" % _rows_box.get_child_count()
	frame.add_theme_stylebox_override("panel", _row_style(accent))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	frame.add_child(column)
	_rows_box.add_child(frame)
	return column


## The same, with a picture down its left side.
func _pictured_row(accent: Color, picture: Control) -> VBoxContainer:
	var column := _panel_row(accent)
	var frame := column.get_parent()
	frame.remove_child(column)
	var beside := HBoxContainer.new()
	beside.add_theme_constant_override("separation", 14)
	frame.add_child(beside)
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	beside.add_child(picture)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beside.add_child(column)
	return column


func _panel_label(
	parent: VBoxContainer, text: String, size: int, colour: Color
) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	parent.add_child(label)
	return label


# ------------------------------------------------------------- Legend panel

func _build_legend_panel() -> void:
	if _title != null:
		_title.text = "Legend"
	if _blurb != null:
		_blurb.text = "Give up the climb and keep the reputation. " \
			+ "Grit, every upgrade, your best height and your camps all go. " \
			+ "Legend points are permanent, and your boulders stay unlocked."

	var accent := Color(1.0, 0.86, 0.52)

	# --- what you already have ---
	var standing := _panel_row(accent)
	_panel_label(standing, "Standing", 19, accent)
	_panel_label(
		standing,
		"%d Legend point%s from %d ascent%s" % [
			GameState.legend_points,
			"" if GameState.legend_points == 1 else "s",
			GameState.legend_count,
			"" if GameState.legend_count == 1 else "s",
		],
		15, COLOUR_DIM
	)
	_panel_label(
		standing,
		"Grit x%.2f    Push x%.2f" % [
			GameState.legend_grit_mult, GameState.legend_push_mult
		],
		15, COLOUR_AFFORD
	)
	if GameState.legend_count <= 0:
		_panel_label(
			standing,
			"Your first Legend also switches your helpers on while you are away.",
			14, Color(0.72, 0.84, 0.72)
		)

	# --- the offer ---
	var offer := _panel_row(accent)
	var available := Prestige.points_available()
	_panel_label(offer, "Become a Legend", 19, accent)

	var lock := Prestige.lock_reason()
	if lock.is_empty():
		_panel_label(
			offer,
			"Worth %d Legend point%s at %s." % [
				available, "" if available == 1 else "s",
				Num.format_height(GameState.best_height)
			],
			15, COLOUR_DIM
		)
		var after := Prestige.grit_mult_for_points(GameState.legend_points + available)
		_panel_label(
			offer,
			"Grit x%.2f afterwards, up from x%.2f." % [
				after, GameState.legend_grit_mult
			],
			15, COLOUR_AFFORD
		)
		var button := Button.new()
		button.text = "Become a Legend  (+%d)" % available
		_make_inviting(button, accent)
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0.0, 38.0)
		button.pressed.connect(_on_prestige_pressed.bind(button))
		offer.add_child(button)
	else:
		_panel_label(offer, lock, 15, COLOUR_LOCKED)
		_panel_label(
			offer,
			"%s still to climb." % Num.format_height(Prestige.metres_to_legend()),
			14, COLOUR_LOCKED
		)

	# --- the camps, which a prestige takes away ---
	var camps := _panel_row(Color(0.62, 0.78, 0.95))
	_panel_label(camps, "Camps", 19, Color(0.62, 0.78, 0.95))
	_panel_label(
		camps,
		"Pick one to start from it now. Lose the boulder and it is back to "
			+ "the bottom. A prestige closes all but the bottom.",
		14, COLOUR_DIM
	)
	for i: int in CampManager.count():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		camps.add_child(row)

		var label := Label.new()
		label.text = "%s     %s" % [
			CampManager.name_of(i), Num.format_height(CampManager.altitude_of(i))
		]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 15)
		label.add_theme_color_override(
			"font_color",
			COLOUR_DIM if CampManager.is_unlocked(i) else COLOUR_LOCKED
		)
		row.add_child(label)

		var pick := Button.new()
		pick.focus_mode = Control.FOCUS_NONE
		pick.custom_minimum_size = Vector2(_side_width(150.0), 30.0)
		pick.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if not CampManager.is_unlocked(i):
			pick.text = CampManager.lock_reason(i)
			pick.disabled = true
		elif CampManager.selected() == i:
			pick.text = "Starting here"
			pick.disabled = true
		else:
			pick.text = "Start here"
			_make_inviting(pick, Color(0.62, 0.78, 0.95))
			pick.pressed.connect(_on_camp_pressed.bind(i))
		row.add_child(pick)


## Asks first. This gives away hours, and it is one tap on a phone.
func _on_prestige_pressed(button: Button) -> void:
	if not button.has_meta("asked"):
		button.set_meta("asked", true)
		button.text = "Give up the climb? Press again to do it"
		_make_inviting(button, COLOUR_TOO_DEAR)
		return
	if Prestige.become_legend() > 0:
		# Ceremony has something to show, and the new climb is behind this.
		close()


func _on_camp_pressed(index: int) -> void:
	if CampManager.select(index):
		_rebuild()


# ------------------------------------------------------------- Powers panel

func _build_powers_panel() -> void:
	if _title != null:
		_title.text = "Powers"
	if _blurb != null:
		_blurb.text = "Won by climbing high enough, and yours for good. Each is free " \
			+ "to use, and then has to recharge. The round buttons are above the upgrades."

	for index: int in HeroPowers.POWERS.size():
		var power: Dictionary = HeroPowers.POWERS[index]
		var id := String(power["id"])
		var won := GameState.powers_unlocked.has(id)
		var accent: Color = power["colour"]
		var plate := UpgradeIcons.plate(
			UpgradeIcons.of_power(index), accent if won else COLOUR_LOCKED,
			62.0 if Platform.is_portrait() else 84.0)
		if not won:
			plate.modulate = Color(0.55, 0.55, 0.60)
		var column := _pictured_row(accent, plate)

		var heading := HBoxContainer.new()
		heading.add_theme_constant_override("separation", 10)
		column.add_child(heading)
		var name_label := Label.new()
		name_label.text = String(power["name"])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_font_size_override("font_size", 19)
		name_label.add_theme_color_override(
			"font_color", accent.lightened(0.2) if won else COLOUR_LOCKED)
		heading.add_child(name_label)

		var state := Label.new()
		state.add_theme_font_size_override("font_size", 15)
		var left := GameState.power_cooldown_left(id)
		if not won:
			state.text = "Reach %s" % Num.format_mark(float(power["unlock"]))
			state.add_theme_color_override("font_color", COLOUR_LOCKED)
		elif left > 0.0:
			state.text = "Ready in %s" % Num.format_duration(left)
			state.add_theme_color_override("font_color", COLOUR_TOO_DEAR)
		else:
			state.text = "Ready"
			state.add_theme_color_override("font_color", COLOUR_GIVES)
		heading.add_child(state)

		_panel_label(
			column, String(power["blurb"]), 14, COLOUR_MEANS if won else COLOUR_LOCKED)
		_panel_label(
			column,
			"Boulder goes %d m higher    Recharges in %s" % [
				roundi(HeroPowers.gain_of(
					power, maxf(GameState.best_height, float(power["unlock"])))),
				Num.format_duration(float(power["cooldown"]))],
			14, COLOUR_GIVES if won else COLOUR_LOCKED)
		if not won:
			var bar := _thin_bar(accent)
			bar.value = clampf(GameState.best_height / float(power["unlock"]), 0.0, 1.0)
			column.add_child(bar)


# ------------------------------------------------------------ Boulder panel

func _build_boulder_panel() -> void:
	if _title != null:
		_title.text = "Boulder"
	if _blurb != null:
		_blurb.text = "Every one of these is a trade. A new one starts from " \
			+ "where you are now, so trying it costs nothing."

	var granite := BoulderCatalog.definition("granite")

	for data: Dictionary in BoulderCatalog.boulders:
		var id := String(data["id"])
		var unlocked := BoulderCatalog.is_unlocked(id)
		var selected := GameState.boulder_id == id
		var accent := Color(0.76, 0.74, 0.70)
		var hex := String(data.get("colour", ""))
		if hex.is_valid_html_color():
			accent = Color(hex)

		# The Meteorite's own colour is nearly black, and so is the panel.
		if accent.v < 0.45:
			accent = Color.from_hsv(accent.h, accent.s * 0.8, 0.62)
		var picture := UpgradeIcons.image(UpgradeIcons.of_boulder(id))
		picture.custom_minimum_size = \
			Vector2.ONE * (64.0 if Platform.is_portrait() else 104.0)
		if not unlocked:
			picture.modulate = Color(0.42, 0.42, 0.48)
		var column := _pictured_row(accent, picture)

		var heading := HBoxContainer.new()
		heading.add_theme_constant_override("separation", 10)
		column.add_child(heading)

		var name_label := Label.new()
		name_label.text = String(data["name"])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_font_size_override("font_size", 19)
		name_label.add_theme_color_override(
			"font_color", accent if unlocked else COLOUR_LOCKED
		)
		heading.add_child(name_label)

		var pick := Button.new()
		pick.focus_mode = Control.FOCUS_NONE
		pick.custom_minimum_size = Vector2(_side_width(170.0), 32.0)
		pick.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if not unlocked:
			pick.text = BoulderCatalog.lock_reason(id)
			pick.disabled = true
		elif selected:
			pick.text = "In your hands"
			pick.disabled = true
		else:
			pick.text = "Push this one"
			_make_inviting(pick, accent)
			pick.pressed.connect(_on_boulder_pressed.bind(id))
		heading.add_child(pick)

		_panel_label(
			column, String(data["desc"]), 14,
			COLOUR_DIM if unlocked else COLOUR_LOCKED
		)

		_boulder_comparison(column, data, granite, unlocked)


## Every boulder described as the difference from Granite, since that is the
## one the player already knows the feel of. What each difference does, not what
## it is called, with the good in green and the price of it in red.
func _boulder_comparison(
	column: VBoxContainer, data: Dictionary, granite: Dictionary, unlocked: bool
) -> void:
	if granite.is_empty() or String(data["id"]) == "granite":
		_panel_label(
			column,
			"%.0f kg. The others are compared with this one." % float(data["mass"]),
			14, COLOUR_MEANS)
		return

	var grit := float(data["grit_mult"]) / float(granite["grit_mult"]) - 1.0
	var weight := float(data["mass"]) / float(granite["mass"]) - 1.0
	# The rock's own grip divides what gets past him when it rolls back.
	var creep := float(granite["friction"]) / float(data["friction"]) - 1.0
	var slip := float(data["slip_mult"]) / float(granite["slip_mult"]) - 1.0
	for line: Array in [
		[grit, grit > 0.0, "Pays %.0f%% %s Grit",
			"more" if grit > 0.0 else "less"],
		[weight, weight < 0.0,
			"%.0f%% %s to push" + " (%d kg)" % roundi(float(data["mass"])),
			"harder" if weight > 0.0 else "easier"],
		[creep, creep < 0.0, "Rolls back %.0f%% %s",
			"more" if creep > 0.0 else "less"],
		[slip, slip < 0.0, "Slips push him back %.0f%% %s",
			"more" if slip > 0.0 else "less"],
	]:
		if is_zero_approx(line[0]):
			continue
		var colour := COLOUR_GIVES if line[1] else COLOUR_TOO_DEAR
		_panel_label(
			column, String(line[2]) % [absf(line[0]) * 100.0, line[3]], 14,
			colour if unlocked else colour.lerp(COLOUR_LOCKED, 0.65))


func _on_boulder_pressed(id: String) -> void:
	if BoulderCatalog.select(id):
		_rebuild()


# ---------------------------------------------------------- Cosmetics panel

func _build_cosmetics_panel() -> void:
	if _title != null:
		_title.text = "Looks"
	if _blurb != null:
		_blurb.text = "Bought with Stardust, which is hidden along the path and " \
			+ "given for deeds. None of it makes the climb any easier. Press a " \
			+ "picture to see him in it."


	for slot: Dictionary in Cosmetics.slots:
		var slot_id := String(slot["id"])
		var column := _panel_row(COLOUR_STARDUST)
		_panel_label(column, String(slot["name"]), 19, COLOUR_STARDUST)
		_panel_label(column, String(slot.get("blurb", "")), 14, COLOUR_DIM)

		for item: Dictionary in Cosmetics.in_slot(slot_id):
			var id := String(item["id"])
			var owned := Cosmetics.is_owned(id)
			var worn := Cosmetics.is_equipped(id)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			column.add_child(row)
			var swatch := LookSwatch.make(
				item, owned, 40.0 if item.has("picture") else 30.0)
			if slot_id != "trail":
				swatch.pressed.connect(_mirror.try_on.bind(item))
				swatch.mouse_entered.connect(_mirror.try_on.bind(item))
			row.add_child(swatch)

			var label := Label.new()
			label.text = String(item["name"])
			if owned:
				label.text += "     %s" % String(item["desc"])
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.add_theme_font_size_override("font_size", 15)
			label.add_theme_color_override(
				"font_color", COLOUR_AFFORD if worn else
					(COLOUR_DIM if owned else COLOUR_LOCKED)
			)
			row.add_child(label)

			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.custom_minimum_size = Vector2(_side_width(170.0), 30.0)
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			if worn:
				button.text = "Worn"
				button.disabled = true
			elif owned:
				button.text = "Wear"
				_make_inviting(button, COLOUR_STARDUST)
				button.pressed.connect(_on_cosmetic_equip.bind(id))
			else:
				var cost := Cosmetics.cost_of(id)
				button.text = "%d Stardust" % cost
				_make_inviting(button, COLOUR_STARDUST)
				button.disabled = not Cosmetics.can_buy(id)
				button.pressed.connect(_on_cosmetic_buy.bind(id))
			row.add_child(button)


func _on_cosmetic_buy(id: String) -> void:
	if Cosmetics.buy(id):
		_mirror.trying = {}
		EventBus.screen_flash_requested.emit(Color(0.82, 0.76, 1.0, 0.12), 0.25)
		_rebuild()


func _on_cosmetic_equip(id: String) -> void:
	if Cosmetics.equip(id):
		_mirror.trying = {}
		_rebuild()


# ------------------------------------------------------- Achievements panel

func _build_achievements_panel() -> void:
	if _title != null:
		_title.text = "Deeds"
	if _blurb != null:
		_blurb.text = "%d of %d earned." % [
			Achievements.earned_count(), Achievements.count()
		]

	for category: Dictionary in Achievements.categories:
		var category_id := String(category["id"])
		var entries := Achievements.in_category(category_id)
		if entries.is_empty():
			continue

		var earned_here := 0
		for data: Dictionary in entries:
			if Achievements.is_earned(String(data["id"])):
				earned_here += 1

		var accent := Color(0.74, 0.86, 0.66)
		var column := _panel_row(accent)
		_panel_label(
			column,
			"%s     %d / %d" % [String(category["name"]), earned_here, entries.size()],
			19, accent
		)

		for data: Dictionary in entries:
			var id := String(data["id"])
			var earned := Achievements.is_earned(id)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			column.add_child(row)
			row.add_child(Tick.make(earned))

			var label := Label.new()
			label.text = "%s     %s" % [
				Achievements.display_name(id),
				Achievements.display_desc(id),
			]
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.add_theme_font_size_override("font_size", 14)
			label.add_theme_color_override(
				"font_color", COLOUR_AFFORD if earned else COLOUR_DIM
			)
			row.add_child(label)

			var right := Label.new()
			right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			right.custom_minimum_size = Vector2(_side_width(170.0), 0.0)
			right.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			right.add_theme_font_size_override("font_size", 13)
			if earned:
				right.text = Achievements.reward_text(id)
				right.add_theme_color_override("font_color", COLOUR_STARDUST)
			else:
				# Progress, so a locked achievement is a target rather than a
				# blank. Hidden ones keep their secret.
				right.text = "" if bool(data["hidden"]) \
					else Achievements.progress_text(id)
				right.add_theme_color_override("font_color", COLOUR_LOCKED)
			row.add_child(right)


# -------------------------------------------------------------- Stats panel

func _build_stats_panel() -> void:
	if _title != null:
		_title.text = "Stats"
	if _blurb != null:
		_blurb.text = "Everything the game has been keeping track of."

	_stat_block("The Climb", Color(0.70, 0.78, 0.88), [
		["Best height", Num.format_height(GameState.best_height)],
		["Zone reached", ZoneManager.zone_name(
			ZoneManager.index_at_height(GameState.best_height))],
		["Summit reached", "%d time%s" % [
			int(GameState.counter_of("summits")),
			"" if int(GameState.counter_of("summits")) == 1 else "s"]],
		["Total distance pushed", Num.format_height(GameState.lifetime_climbed)],
		["Runs started", Num.format(float(GameState.total_runs))],
		["Time played", Num.format_duration(GameState.total_play_time)],
	])

	var next_power := ""
	for power: Dictionary in HeroPowers.POWERS:
		if not GameState.powers_unlocked.has(String(power["id"])):
			next_power = "%s at %s" % [
				power["name"], Num.format_mark(float(power["unlock"]))]
			break
	_stat_block("Hero powers", Color(0.95, 0.46, 0.40), [
		["Won", "%d / %d" % [
			GameState.powers_unlocked.size(), HeroPowers.POWERS.size()]],
		["Next one", "none left to win" if next_power.is_empty() else next_power],
		["Times used", Num.format(GameState.counter_of("powers_used"))],
	])

	_stat_block("Grit", Color(0.98, 0.86, 0.54), [
		["Grit now", Num.format(GameState.grit)],
		["Grit earned, ever", Num.format(GameState.lifetime_grit)],
		["Grit per second", Num.format_rate(GameState.grit_per_second())],
		["Upgrade levels owned", str(UpgradeManager.total_levels())],
		["Grit multiplier", "x%.2f" % GameState.total_grit_mult()],
		["Push multiplier", "x%.2f" % GameState.total_push_mult()],
	])

	_stat_block("Hands", Color(0.86, 0.62, 0.52), [
		["Grip lost", Num.format(float(GameState.lifetime_slips))],
		["Second winds", Num.format(GameState.counter_of("second_winds"))],
		["Mud crossed", Num.format(GameState.counter_of("mud_crossed"))],
		["Ice crossed", Num.format(GameState.counter_of("ice_crossed"))],
		["Gusts weathered", Num.format(GameState.counter_of("wind_gusts"))],
		["Near lightning strikes",
			Num.format(GameState.counter_of("lightning_survived"))],
	])

	_stat_block("Legend", Color(1.0, 0.86, 0.52), [
		["Ascents given up", str(GameState.legend_count)],
		["Legend points", str(GameState.legend_points)],
		["Camps open", "%d / %d" % [GameState.camps_unlocked, CampManager.count()]],
		["Helpers push", "%s of your own push" % Num.format_percent(
			GameState.helper_push_force
				/ StatInfo.own_push(GameState.total_push_mult()))],
		["Earning while away", Num.format_rate(GameState.effective_idle_rate())],
	])

	_stat_block("Collection", COLOUR_STARDUST, [
		["Stardust", str(GameState.stardust)],
		["Stardust found, ever", str(GameState.lifetime_stardust)],
		["Caches found", Num.format(GameState.counter_of("caches_found"))],
		["Boulders unlocked", "%d / %d" % [
			GameState.boulders_unlocked.size(), BoulderCatalog.count()]],
		["Cosmetics owned", "%d / %d" % [
			Cosmetics.owned_count(), Cosmetics.count()]],
		["Achievements", "%d / %d" % [
			Achievements.earned_count(), Achievements.count()]],
		["Moods witnessed", Num.format(GameState.counter_of("events_seen"))],
	])


## One titled group of label/value pairs.
func _stat_block(heading: String, accent: Color, rows: Array) -> void:
	var column := _panel_row(accent)
	_panel_label(column, heading, 19, accent)
	for entry: Variant in rows:
		var pair: Array = entry
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		column.add_child(row)

		var label := Label.new()
		label.text = String(pair[0])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 15)
		label.add_theme_color_override("font_color", COLOUR_DIM)
		row.add_child(label)

		var value := Label.new()
		value.text = String(pair[1])
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.custom_minimum_size = Vector2(_side_width(200.0), 0.0)
		value.add_theme_font_size_override("font_size", 15)
		value.add_theme_color_override("font_color", Color(0.90, 0.88, 0.84))
		row.add_child(value)


func _refresh_row(id: String, row: Dictionary) -> void:
	var level := UpgradeManager.level_of(id)
	var max_level := UpgradeManager.max_level_of(id)
	var level_label: Label = row["level"]
	level_label.text = "%d / %d" % [level, max_level]
	(row["bar"] as ProgressBar).value = level / float(maxi(max_level, 1))

	var lock := UpgradeManager.lock_reason(id)
	(row["plate"] as Control).modulate = \
		Color.WHITE if lock.is_empty() else Color(0.45, 0.45, 0.50)
	var cost: Label = row["cost"]
	var eta: Label = row["eta"]
	var buy: Button = row["buy"]

	if not lock.is_empty():
		# Locked: what it will give, so there is a reason to go and unlock it,
		# but greyed, with the requirement where the numbers would be.
		_show_gains(row, UpgradeManager.next_level_gains(id), COLOUR_LOCKED)
		(row["measure"] as Label).text = "Locked - %s" % lock
		cost.text = "-"
		cost.add_theme_color_override("font_color", COLOUR_LOCKED)
		eta.text = ""
		buy.text = "Locked"
		buy.disabled = true
		buy.tooltip_text = lock
		return

	if UpgradeManager.is_maxed(id):
		_show_gains(row, UpgradeManager.total_gains(id), COLOUR_MAXED, true)
		cost.text = "MAX"
		cost.add_theme_color_override("font_color", COLOUR_MAXED)
		eta.text = ""
		buy.text = "Maxed"
		buy.disabled = true
		buy.tooltip_text = ""
		return

	_show_gains(row, UpgradeManager.next_level_gains(id), COLOUR_GIVES)

	var price := UpgradeManager.cost_of(id)
	cost.text = "%s Grit" % Num.format(price)
	buy.text = "Buy"
	buy.disabled = false
	buy.tooltip_text = "%s\n\nNext level: %s\nTo max (%d more): %s" % [
		String(UpgradeManager.definition(id).get("desc", "")),
		"%s Grit" % Num.format(price),
		max_level - UpgradeManager.level_of(id),
		"%s Grit" % Num.format(UpgradeManager.cost_to_max(id)),
	]

	var wait := GameState.seconds_to_afford(price)
	if wait > 0.5:
		eta.text = "~%s away" % Num.format_duration(wait)
	else:
		eta.text = ""
	eta.visible = not eta.text.is_empty()


## The three lines that say what an upgrade does: what it gives, what that
## means on the hill, and the numbers behind it.
func _show_gains(
	row: Dictionary, gains: Array[Dictionary], colour: Color, total: bool = false
) -> void:
	var gives: Array[String] = []
	var means: Array[String] = []
	var measures: Array[String] = []
	for gain: Dictionary in gains:
		gives.append(String(gain["gives"]))
		means.append(String(gain["means"]))
		measures.append(
			"%s: %s with it, %s without" % [
				gain["measure"], gain["after"], gain["before"]]
			if total else
			"%s: now %s, then %s" % [gain["measure"], gain["before"], gain["after"]]
		)
	if gains.is_empty():
		gives.append("Nothing more to gain")
		means.append("Your other upgrades already have this as good as it gets.")
	elif total:
		gives[0] = "In all: " + gives[0][0].to_lower() + gives[0].substr(1)
	var effect := row["effect"] as Label
	effect.text = "\n".join(gives)
	effect.add_theme_color_override("font_color", colour)
	var meaning := row["means"] as Label
	meaning.text = " ".join(means)
	meaning.add_theme_color_override(
		"font_color", COLOUR_LOCKED if colour == COLOUR_LOCKED else COLOUR_MEANS)
	var measure := row["measure"] as Label
	measure.text = "\n".join(measures)
	measure.visible = not measures.is_empty()


## Per-frame pass: only the things that change as Grit ticks up.
func _refresh_affordable() -> void:
	for id: String in _rows:
		var row: Dictionary = _rows[id]
		var frame: Control = row["frame"]
		if not frame.visible:
			continue
		if UpgradeManager.is_maxed(id) or not UpgradeManager.is_unlocked(id):
			continue
		var buy: Button = row["buy"]
		var cost: Label = row["cost"]
		var affordable := UpgradeManager.can_buy(id)
		buy.disabled = not affordable
		cost.add_theme_color_override(
			"font_color", COLOUR_AFFORD if affordable else COLOUR_TOO_DEAR
		)


func _refresh_grit(force: bool = false) -> void:
	if _grit_label == null:
		return
	if force or not is_equal_approx(_shown_grit, GameState.grit) \
			or _shown_stardust != GameState.stardust:
		_shown_grit = GameState.grit
		_shown_stardust = GameState.stardust
		# Stardust only appears once you have found some - a currency you
		# cannot yet earn is just a confusing zero.
		if GameState.lifetime_stardust > 0:
			_grit_label.text = "%s Grit     %d Stardust" % [
				Num.format(GameState.grit), GameState.stardust
			]
		else:
			_grit_label.text = "%s Grit" % Num.format(GameState.grit)


func _process(delta: float) -> void:
	if not _open:
		return
	_dots_wait -= delta
	if _dots_wait <= 0.0:
		_dots_wait = 0.5
		_refresh_dots()
	_refresh_grit()
	_refresh_affordable()


# -------------------------------------------------------------------- purchase

func _on_buy_pressed(id: String) -> void:
	# Shift-click buys as many levels as the Grit allows. Past the first hour
	# the trees have enough cheap levels that clicking each one is busywork.
	var bulk := Input.is_key_pressed(KEY_SHIFT)
	var bought := UpgradeManager.buy_many(id) if bulk else \
			(1 if UpgradeManager.buy(id) else 0)
	if bought <= 0:
		return
	# buy() already fired upgrade_purchased, which rebuilt the list.
	EventBus.screen_flash_requested.emit(Color(1.0, 0.95, 0.75, 0.10), 0.18)
