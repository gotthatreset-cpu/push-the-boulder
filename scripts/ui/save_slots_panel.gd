class_name SaveSlotsPanel
extends VBoxContainer
## The save chooser: five slots, each either a climb in progress or empty.
##
## Shared by the main menu (pick one and play) and the pause menu (switch
## saves mid-game, which saves the current one first).
##
## Every row is built from SaveManager.slot_summary(), which reads the file
## and pulls four numbers out WITHOUT loading it. Loading each slot to look at
## it would mean five full loads, five sets of signals, and four of them undone
## again - and any bug in that would quietly corrupt whichever one you were
## actually playing.

signal slot_chosen(index: int)

## Set false in the main menu, where there is nothing to go back to.
@export var show_current_marker: bool = true

var _confirming_erase: int = -1


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	refresh()


func refresh() -> void:
	for child: Node in get_children():
		child.queue_free()

	for i: int in SaveManager.SLOT_COUNT:
		add_child(_build_row(i))


func _build_row(index: int) -> Control:
	var summary := SaveManager.slot_summary(index)
	var exists := bool(summary["exists"])
	var is_current := show_current_marker and index == SaveManager.slot

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _row_style(is_current, exists))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	frame.add_child(row)
	var portrait := Platform.is_portrait()

	# --- left: what is in it ---
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 2)
	row.add_child(column)

	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	column.add_child(heading)

	var name_label := Label.new()
	name_label.text = "Save %d" % (index + 1)
	name_label.add_theme_font_size_override("font_size", UiTheme.FONT_LABEL)
	name_label.add_theme_color_override(
		"font_color", UiTheme.ACCENT if exists else UiTheme.TEXT_FAINT
	)
	heading.add_child(name_label)

	if is_current:
		var marker := Label.new()
		marker.text = "in play"
		marker.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		marker.add_theme_color_override("font_color", UiTheme.GOOD)
		marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		heading.add_child(marker)

	var detail := Label.new()
	detail.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
	detail.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	if exists:
		detail.text = "%s   %s   %s Grit   %s played" % [
			String(summary["zone"]),
			Num.format_height(float(summary["best_height"])),
			Num.format(float(summary["grit"])),
			Num.format_duration(float(summary["play_time"])),
		]
		var legend := int(summary["legend"])
		if legend > 0:
			detail.text += "   %d Legend" % legend
	else:
		detail.text = "Empty"
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail)

	if exists and int(summary["saved_unix"]) > 0:
		var when := Label.new()
		when.text = "last played %s" % _ago(int(summary["saved_unix"]))
		when.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		when.add_theme_color_override("font_color", UiTheme.TEXT_FAINT)
		column.add_child(when)

	# --- right: the buttons, stacked when the screen is upright ---
	var buttons: BoxContainer = VBoxContainer.new() if portrait \
		else HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6 if portrait else 14)
	row.add_child(buttons)

	var play := Button.new()
	play.text = "Continue" if exists else "New climb"
	play.focus_mode = Control.FOCUS_NONE
	play.custom_minimum_size = Vector2(116.0 if portrait else 150.0, 38.0)
	play.pressed.connect(_on_play_pressed.bind(index))
	play.mouse_entered.connect(AudioManager.hover)
	buttons.add_child(play)

	var erase := Button.new()
	erase.focus_mode = Control.FOCUS_NONE
	erase.custom_minimum_size = Vector2(110.0, 38.0)
	erase.disabled = not exists
	# Two-step delete, in place: the first press turns the button into the
	# confirmation. A modal dialog for this would be heavier than the action,
	# and an unguarded delete button next to "Continue" is a trap.
	if _confirming_erase == index:
		erase.text = "Sure?"
		erase.add_theme_color_override("font_color", UiTheme.BAD)
	else:
		erase.text = "Erase"
	erase.pressed.connect(_on_erase_pressed.bind(index))
	buttons.add_child(erase)

	return frame


func _row_style(is_current: bool, exists: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = UiTheme.PANEL_RAISED if exists else UiTheme.PANEL.darkened(0.2)
	style.border_color = UiTheme.GOOD if is_current else (
		UiTheme.BORDER if exists else UiTheme.BORDER.darkened(0.3)
	)
	style.border_width_left = 3
	style.set_corner_radius_all(3)
	style.content_margin_left = 16.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


# ------------------------------------------------------------------- actions

func _on_play_pressed(index: int) -> void:
	AudioManager.click()
	_confirming_erase = -1
	slot_chosen.emit(index)


func _on_erase_pressed(index: int) -> void:
	AudioManager.click()
	if _confirming_erase != index:
		_confirming_erase = index
		refresh()
		return
	_confirming_erase = -1
	SaveManager.erase_slot(index)
	refresh()


## "3 minutes ago", "yesterday", "12 Mar". Precise enough to tell two saves
## apart, which is the only thing this has to do.
static func _ago(unix: int) -> String:
	var seconds := int(Time.get_unix_time_from_system()) - unix
	if seconds < 90:
		return "just now"
	if seconds < 3600:
		return "%d minutes ago" % (seconds / 60)
	if seconds < 86400:
		var hours := seconds / 3600
		return "%d hour%s ago" % [hours, "" if hours == 1 else "s"]
	if seconds < 172800:
		return "yesterday"
	if seconds < 2592000:
		return "%d days ago" % (seconds / 86400)
	var when := Time.get_datetime_dict_from_unix_time(unix)
	return "%d/%d/%d" % [when["day"], when["month"], when["year"]]
