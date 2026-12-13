extends CanvasLayer
## HUD - deliberately sparse. The whole appeal of the game is the view, so the
## interface stays out of the lower-middle of the screen where the boulder and
## hands are, and nothing animates unless it has something to say.
##
## Expected children (see hud.tscn):
##   Vignette      ColorRect with vignette.gdshader
##   Flash         ColorRect, full-screen, alpha 0
##   Stats/Grit    Label
##   Stats/Height  Label
##   Stats/Best    Label
##   Zone          Label
##   StaminaBar    ProgressBar
##   Floaters      Control (parent for floating "+Grit" labels)
##   RunEnd        PanelContainer, hidden
##   ShopHint      Label ("Tab - Upgrades"), brightens when something is
##                 affordable. Named ShopHint because RunEnd/Box already has a
##                 child called Hint.
##   Toasts        VBoxContainer, top-right, parent for notification cards

const STAMINA_FULL := Color(0.78, 0.86, 0.62)
const STAMINA_LOW := Color(0.88, 0.42, 0.30)
const LOW_STAMINA_RATIO := 0.3

## How long a toast stays on screen before sliding away.
const TOAST_HOLD := 3.2

@export var zone_name: String = "Meadow"

var _vignette: ColorRect
var _flash: ColorRect
var _grit_label: Label
var _height_label: Label
var _best_label: Label
var _zone_label: Label
var _stamina_bar: ProgressBar
var _floaters: Control
var _run_end: PanelContainer
var _run_end_title: Label
var _run_end_detail: Label

var _hint: Label

var _shown_grit: float = -1.0
var _stamina_ratio: float = 1.0
## Tracks whether anything was affordable last frame, so the hint only animates
## on the transition rather than pulsing forever.
var _could_afford: bool = false
var _hint_checked_at_grit: float = -1.0
var _shown_to_next_zone: int = -999999

var _toasts: VBoxContainer
var _upgrade_bar: UpgradeBar
var _power_bar: PowerBar
## Controls pinned to the bottom, with the offsets they had before the
## upgrade row pushed them up.
var _bottom_pinned: Array[Dictionary] = []
var _toast_queue: Array[Dictionary] = []
var _toast_showing: bool = false
var _told_of_legend: bool = false
const FLOATER_GAP_MSEC := 1300
var _unshown_grit: float = 0.0
var _last_floater: int = -FLOATER_GAP_MSEC


func _ready() -> void:
	_vignette = get_node_or_null("Vignette") as ColorRect
	_flash = get_node_or_null("Flash") as ColorRect
	_grit_label = get_node_or_null("Stats/Grit") as Label
	_height_label = get_node_or_null("Stats/Height") as Label
	_best_label = get_node_or_null("Stats/Best") as Label
	_zone_label = get_node_or_null("Zone") as Label
	_stamina_bar = get_node_or_null("StaminaBar") as ProgressBar
	_floaters = get_node_or_null("Floaters") as Control
	_run_end = get_node_or_null("RunEnd") as PanelContainer
	_run_end_title = get_node_or_null("RunEnd/Box/Title") as Label
	_run_end_detail = get_node_or_null("RunEnd/Box/Detail") as Label
	# NOT "Hint" - that name is already taken by the label inside RunEnd/Box.
	_hint = get_node_or_null("ShopHint") as Label
	_toasts = get_node_or_null("Toasts") as VBoxContainer

	if _hint != null:
		_hint.text = _shop_hint(false)
		_hint.modulate.a = 0.45

	# The upgrade row owns the bottom of the screen. Built in code because its
	# cards follow upgrades.json rather than a fixed layout, and added last so
	# it draws over the vignette.
	#
	# Everything that was already pinned to the bottom has to move up by
	# exactly its height, or the row covers it.
	# The row grows on tall viewports, so the lift is re-applied from the
	# SAVED originals each time rather than subtracted again - subtracting
	# repeatedly would walk these two up the screen on every resize.
	_upgrade_bar = UpgradeBar.new()
	_upgrade_bar.name = "UpgradeBar"
	for node: Control in [_stamina_bar, _hint]:
		if node != null:
			_bottom_pinned.append({
				"node": node, "top": node.offset_top, "bottom": node.offset_bottom,
			})
	add_child(_upgrade_bar)
	_power_bar = PowerBar.new()
	add_child(_power_bar)
	_power_bar.bar_height_changed.connect(func(_h: float) -> void:
		_on_bar_height_changed(_upgrade_bar.current_height()))
	get_viewport().size_changed.connect(_layout_top)
	Platform.safe_area_changed.connect(_on_safe_area_changed)
	_layout_top()
	_upgrade_bar.bar_height_changed.connect(_on_bar_height_changed)
	_on_bar_height_changed(_upgrade_bar.current_height())

	_apply_theme()

	if _zone_label != null:
		_zone_label.text = zone_name
	if _run_end != null:
		_run_end.visible = false
		_run_end.modulate.a = 0.0
	if _flash != null:
		_flash.color.a = 0.0

	EventBus.height_changed.connect(_on_height_changed)
	EventBus.stamina_changed.connect(_on_stamina_changed)
	EventBus.run_started.connect(_on_run_started)
	EventBus.run_ended.connect(_on_run_ended)
	EventBus.grit_awarded.connect(_on_grit_awarded)
	EventBus.milestone_reached.connect(_on_milestone)
	EventBus.zone_changed.connect(_on_zone_changed)
	EventBus.screen_flash_requested.connect(_on_flash_requested)

	# Stage 5: things worth telling the player about, as a toast queue.
	EventBus.achievement_unlocked.connect(_on_achievement)
	EventBus.cache_found.connect(_on_cache_found)
	EventBus.stardust_awarded.connect(_on_stardust_awarded)
	EventBus.random_event_started.connect(_on_random_event)
	EventBus.became_legend.connect(_on_became_legend)
	EventBus.offline_earnings.connect(_on_offline_earnings)
	EventBus.camp_unlocked.connect(_on_camp_unlocked)
	EventBus.boulder_unlocked.connect(_on_boulder_unlocked)
	EventBus.power_unlocked.connect(_on_power_unlocked)

	_refresh_grit(true)
	_refresh_best()


func _exit_tree() -> void:
	if Platform.safe_area_changed.is_connected(_on_safe_area_changed):
		Platform.safe_area_changed.disconnect(_on_safe_area_changed)


func _on_safe_area_changed(_area: Rect2i) -> void:
	_layout_top()


## Place the top of the HUD and the run summary for this screen.
##
## Side by side in landscape. Upright there is no width for that, so the
## readouts, the zone line and the notifications stack down the screen, all of
## it below the notch.
func _layout_top() -> void:
	var portrait := Platform.is_portrait()
	var top := float(Platform.inset_top())
	var stats := get_node_or_null("Stats") as Control
	if stats != null:
		stats.position = Vector2(
			Platform.inset_left() + (18.0 if portrait else 26.0),
			top + (8.0 if portrait else 20.0)
		)
	if _zone_label != null:
		_zone_label.offset_top = top + (118.0 if portrait else 18.0)
		_zone_label.offset_bottom = _zone_label.offset_top + 28.0
	if _toasts != null:
		_toasts.anchor_left = 0.0 if portrait else 1.0
		_toasts.offset_left = 16.0 if portrait else -460.0
		_toasts.offset_right = -16.0 if portrait else -24.0
		_toasts.offset_top = top + (156.0 if portrait else 24.0)
		_toasts.offset_bottom = _toasts.offset_top + 376.0
	if _run_end != null:
		# Above the rock rather than over it.
		var middle := 0.385 if portrait else 0.5
		_run_end.anchor_top = middle
		_run_end.anchor_bottom = middle
		_run_end.offset_left = -210.0 if portrait else -240.0
		_run_end.offset_right = 210.0 if portrait else 240.0
	if _hint != null:
		# A touch screen has a real Upgrades button in the same corner.
		_hint.visible = not Platform.touch


## Keep whatever is pinned to the bottom clear of the upgrade row, and of the
## round hero buttons on top of it once there are any.
func _on_bar_height_changed(height: float) -> void:
	_power_bar.set_lift(height)
	height += _power_bar.current_height()
	for entry: Dictionary in _bottom_pinned:
		var node := entry["node"] as Control
		if is_instance_valid(node):
			node.offset_top = float(entry["top"]) - height
			node.offset_bottom = float(entry["bottom"]) - height


func _process(_delta: float) -> void:
	# Grit changes on run end now, and on every purchase from Stage 2, so it
	# is polled rather than pushed - but only written when it actually moves.
	_refresh_grit(false)
	_refresh_hint()


## The hint brightens the moment something becomes affordable, and dims again
## once it has been spent. It animates only on the transition - a permanently
## pulsing label in the corner of a first-person game is maddening.
func _refresh_hint() -> void:
	if _hint == null:
		return
	# Scanning 44 upgrades builds a lock-reason string for each one, so it is
	# gated on the only thing that can change the answer.
	if is_equal_approx(_hint_checked_at_grit, GameState.grit):
		return
	_hint_checked_at_grit = GameState.grit

	var affordable := _anything_affordable()
	if affordable == _could_afford:
		return
	_could_afford = affordable
	var tween := create_tween().set_trans(Tween.TRANS_SINE)
	if affordable:
		_hint.text = _shop_hint(true)
		tween.tween_property(_hint, "modulate:a", 1.0, 0.25)
	else:
		_hint.text = _shop_hint(false)
		tween.tween_property(_hint, "modulate:a", 0.45, 0.6)


func _anything_affordable() -> bool:
	for up: Dictionary in UpgradeManager.upgrades:
		if UpgradeManager.can_buy(String(up["id"])):
			return true
	return false


# --- signal handlers -------------------------------------------------------

## Always in metres. Kilometres to two places only move every ten metres, so
## above a thousand he looked as if he had stopped.
static func _metres(height: float) -> String:
	if height < 1000.0:
		return Num.format_height(height)
	var whole := str(floori(height))
	return "%s,%s m" % [whole.left(-3), whole.right(3)]


func _on_height_changed(_height: float) -> void:
	if _height_label != null:
		# Where he is on the mountain, not how far this run has come: started
		# from a camp at 1200 m, that said "1.9 m".
		_height_label.text = _metres(GameState.altitude())
	if not _told_of_legend and GameState.legend_count == 0 \
			and Prestige.can_become_legend():
		_told_of_legend = true
		if not Achievements.is_earned("first_legend"):
			_toast(
				"You could become a Legend",
				"Start the climb again, stronger for good. It is in Upgrades, under Legend.",
				Color(1.0, 0.86, 0.52)
			)
	_refresh_zone_label()


## "Meadow     46 m to Forest". Knowing how far the next zone is turns a long
## climb into a target, which is most of what makes an incremental readable.
## Rewritten only when the whole-metre figure changes, not 60 times a second.
func _refresh_zone_label() -> void:
	if _zone_label == null:
		return
	var remaining := ZoneManager.metres_to_next_zone(GameState.altitude())
	var rounded := roundi(remaining)
	if rounded == _shown_to_next_zone:
		return
	_shown_to_next_zone = rounded

	var current := ZoneManager.zone_name(ZoneManager.current_index)
	if remaining < 0.0:
		# Top zone: the only thing left above you is the summit.
		_zone_label.text = "%s     %s to the summit" % [
			current,
			Num.format_height(maxf(
				ZoneManager.summit_height - GameState.altitude(), 0.0
			)),
		]
	else:
		_zone_label.text = "%s     %s to %s" % [
			current,
			Num.format_height(remaining),
			ZoneManager.zone_name(ZoneManager.current_index + 1),
		]


func _on_stamina_changed(current: float, maximum: float) -> void:
	_stamina_ratio = clampf(current / maxf(maximum, 0.001), 0.0, 1.0)
	if _stamina_bar != null:
		_stamina_bar.max_value = maximum
		_stamina_bar.value = current
		# Recolour through the bar's fill stylebox.
		var fill := _stamina_bar.get_theme_stylebox("fill")
		if fill is StyleBoxFlat:
			var t := clampf(
				inverse_lerp(LOW_STAMINA_RATIO, 0.0, _stamina_ratio), 0.0, 1.0
			)
			(fill as StyleBoxFlat).bg_color = STAMINA_FULL.lerp(STAMINA_LOW, t)

	if _vignette != null and _vignette.material is ShaderMaterial:
		var mat := _vignette.material as ShaderMaterial
		var amount := clampf(
			inverse_lerp(LOW_STAMINA_RATIO, 0.0, _stamina_ratio), 0.0, 1.0
		)
		mat.set_shader_parameter("amount", amount * 0.85)
		# Keep the vignette circular regardless of window shape.
		var size := get_viewport().get_visible_rect().size
		if size.y > 0.0:
			mat.set_shader_parameter("aspect_correction", size.x / size.y)


func _on_run_started() -> void:
	if GameState.total_runs == 1:
		_toast(
			"He climbs on his own",
			"One bar, one climb. Spend Grit on the cards below and the next one goes higher."
				if Platform.touch else
			"One bar, one climb. Spend Grit with Tab and the next one goes higher.",
			UiTheme.ACCENT
		)
	if _run_end == null:
		return
	var tw := create_tween()
	tw.tween_property(_run_end, "modulate:a", 0.0, 0.25)
	# Unless another run ended while this was fading.
	tw.tween_callback(func() -> void:
		if GameState.run_active:
			_run_end.visible = false
	)


func _on_run_ended(peak_height: float, grit_earned: float) -> void:
	_refresh_best()
	# The top has a panel of its own.
	if GameState.at_summit and _zone_label != null:
		_zone_label.text = "The summit"
	if _run_end == null or GameState.at_summit:
		return
	if _run_end_title != null:
		_run_end_title.text = "He has nothing left" if GameState.ran_dry \
			else "He can't get it any higher" if GameState.gave_up \
			else "The boulder got away"
	if _run_end_detail != null:
		_run_end_detail.text = "Reached %s   ·   +%s Grit" % [
			Num.format_height(GameState.run_start_altitude + peak_height),
			Num.format(grit_earned)
		]
	var again := get_node_or_null("RunEnd/Box/Hint") as Label
	if again != null:
		again.text = "Back to the bottom. Spend your Grit and go higher." if GameState.ran_dry \
			else "Back to the bottom. More Strength will get it further." \
			if GameState.gave_up else "Back to the bottom"
	_run_end.visible = true
	_run_end.scale = Vector2(0.94, 0.94)
	_run_end.pivot_offset = _run_end.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_run_end, "modulate:a", 1.0, 0.3)\
		.set_ease(Tween.EASE_OUT)
	tw.tween_property(_run_end, "scale", Vector2.ONE, 0.35)\
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)


func _on_grit_awarded(amount: float, world_position: Vector2) -> void:
	# The climb pays every metre, and late on that is several times a second.
	# Added up, so the numbers can be read instead of piling on each other.
	_unshown_grit += amount
	var now := Time.get_ticks_msec()
	if now - _last_floater < FLOATER_GAP_MSEC and GameState.run_active:
		return
	_last_floater = now
	_spawn_floater("+%s Grit" % Num.format(_unshown_grit), world_position)
	_unshown_grit = 0.0


func _on_milestone(height: float) -> void:
	_spawn_floater_at_centre("%s!" % Num.format_height(height))
	_do_flash(Color(1.0, 0.96, 0.82), 0.18)


## Generic flash request from anywhere. `duration` is treated as the hold
## time; the peak alpha is kept modest so a milestone never whites out the
## view the player is meant to be enjoying.
func _on_flash_requested(colour: Color, duration: float) -> void:
	_do_flash(colour, clampf(duration, 0.05, 0.3))


func _on_zone_changed(_index: int, new_zone_name: String) -> void:
	zone_name = new_zone_name
	if _zone_label == null:
		return
	# Force a rewrite rather than setting the text here: _refresh_zone_label
	# owns the format, and two places writing one label is how they end up
	# disagreeing.
	_shown_to_next_zone = -999999
	_refresh_zone_label()
	# Fade the new name in rather than snapping it.
	_zone_label.modulate.a = 0.0
	create_tween().tween_property(_zone_label, "modulate:a", 1.0, 0.6)
	# Entering a new zone is worth a look upward - the arms and camera sell the
	# scale of what is above you.
	EventBus.screen_flash_requested.emit(Color(1.0, 1.0, 0.94, 0.14), 0.4)


## Bring the HUD into the game's palette, and give every label an outline.
##
## The HUD sits over a bright hillside and a dark rock, so there is no text
## colour that reads against both - which is why the original white-ish labels
## disappeared over the snow. A dark outline fixes that regardless of what is
## behind, and costs nothing.
func _apply_theme() -> void:
	var sized := {
		_grit_label: UiTheme.FONT_TITLE,
		_height_label: UiTheme.FONT_HEADING,
		_best_label: UiTheme.FONT_BODY,
		_zone_label: UiTheme.FONT_LABEL,
		_hint: UiTheme.FONT_BODY,
	}
	var coloured := {
		_grit_label: UiTheme.ACCENT,
		_height_label: UiTheme.TEXT,
		_best_label: UiTheme.TEXT_DIM,
		_zone_label: UiTheme.TEXT,
		_hint: UiTheme.ACCENT_GLOW,
	}

	for node: Variant in sized:
		var label := node as Label
		if label == null:
			continue
		label.add_theme_font_size_override("font_size", int(sized[node]))
		label.add_theme_color_override("font_color", coloured[node])
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		label.add_theme_constant_override("outline_size", 5)

	if _run_end_title != null:
		_run_end_title.add_theme_color_override("font_color", UiTheme.BAD)
		_run_end_title.add_theme_font_size_override(
			"font_size", UiTheme.FONT_HEADING
		)
	if _run_end_detail != null:
		_run_end_detail.add_theme_color_override("font_color", UiTheme.ACCENT)

	# The stamina bar picks up the theme's own bar styles, then the low-stamina
	# recolour below writes over the fill as it drains.
	if _stamina_bar != null:
		_stamina_bar.add_theme_stylebox_override(
			"background", UiTheme.theme.get_stylebox("background", "ProgressBar")
		)
		var fill := UiTheme.theme.get_stylebox("fill", "ProgressBar").duplicate()
		_stamina_bar.add_theme_stylebox_override("fill", fill)


# --- toasts (Stage 5) ------------------------------------------------------

## Notifications arrive in bursts - cross a milestone, earn an achievement,
## unlock a camp and find a cache in the same second - so they QUEUE rather
## than stack on top of each other. One at a time, each readable, in the order
## they happened.
func _toast(title: String, detail: String, accent: Color) -> void:
	_toast_queue.append({ "title": title, "detail": detail, "accent": accent })
	if not _toast_showing:
		_show_next_toast()


func _show_next_toast() -> void:
	if _toasts == null or _toast_queue.is_empty():
		_toast_showing = false
		return
	_toast_showing = true

	var entry: Dictionary = _toast_queue.pop_front()

	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.07, 0.09, 0.92)
	style.border_color = entry["accent"]
	style.border_width_left = 3
	style.set_corner_radius_all(4)
	style.content_margin_left = 16.0
	style.content_margin_right = 20.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 9.0
	frame.add_theme_stylebox_override("panel", style)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 1)
	frame.add_child(column)

	var title_label := Label.new()
	title_label.text = String(entry["title"])
	title_label.add_theme_font_size_override("font_size", 17)
	title_label.add_theme_color_override("font_color", entry["accent"])
	column.add_child(title_label)

	if not String(entry["detail"]).is_empty():
		var detail_label := Label.new()
		detail_label.text = String(entry["detail"])
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_label.add_theme_font_size_override("font_size", 14)
		detail_label.add_theme_color_override(
			"font_color", Color(0.72, 0.70, 0.67)
		)
		column.add_child(detail_label)

	_toasts.add_child(frame)
	frame.modulate.a = 0.0

	# Slide in from the right edge, hold, slide back out.
	frame.position.x = 60.0
	var tween := create_tween()
	tween.set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(frame, "modulate:a", 1.0, 0.2)
	tween.tween_property(frame, "position:x", 0.0, 0.28)
	tween.chain().tween_interval(TOAST_HOLD)
	tween.chain().tween_property(frame, "modulate:a", 0.0, 0.3)
	tween.chain().tween_callback(func() -> void:
		frame.queue_free()
		_show_next_toast()
	)


func _on_achievement(id: String, display: String, description: String) -> void:
	var reward := Achievements.reward_text(id)
	var detail := description
	if not reward.is_empty():
		detail += "     +%s" % reward
	_toast("%s" % display, detail, Color(0.74, 0.90, 0.64))


func _on_cache_found(stardust: int, _world_position: Vector2) -> void:
	_toast(
		"Cache found",
		"+%d Stardust" % stardust,
		Color(0.80, 0.74, 1.0)
	)


func _on_stardust_awarded(_amount: int, world_position: Vector2) -> void:
	# The toast says how much; the floater says where it came from.
	if world_position != Vector2.ZERO:
		_spawn_floater("Stardust", world_position)


func _on_random_event(_id: String, display: String, description: String) -> void:
	_toast(display, description, Color(0.66, 0.82, 0.95))


## Ceremony says it, and louder. What is waiting in the queue is about the climb
## that has just been given up - camps that are shut again, mostly.
func _on_became_legend(_legend_count: int, _points_earned: int) -> void:
	_toast_queue.clear()
	if _toasts != null:
		for shown: Node in _toasts.get_children():
			(shown as CanvasItem).visible = false
	_refresh_best()


func _on_offline_earnings(grit: float, seconds_away: int, capped: bool) -> void:
	if grit <= 0.0 or seconds_away < 60:
		return
	var detail := "Your helpers earned %s Grit while you were away." % Num.format(grit)
	if capped:
		detail += "  (capped at 8 hours)"
	_toast("Welcome back", detail, Color(0.78, 0.86, 0.70))


func _on_camp_unlocked(_index: int, camp_name: String) -> void:
	_toast("%s opened" % camp_name, "You can choose to start here, on the Legend tab.",
		Color(0.62, 0.78, 0.95))


func _on_boulder_unlocked(_id: String, display_name: String) -> void:
	_toast("%s unlocked" % display_name, "Choose it on the Boulder tab.",
		Color(0.84, 0.80, 0.74))


func _on_power_unlocked(id: String) -> void:
	var power := HeroPowers.find(id)
	_toast(
		"New hero power: %s" % power["name"],
		"%s %s" % [power["blurb"], "Tap its round button." if Platform.touch
			else "Click its round button, or press %d." % (
				HeroPowers.POWERS.find(power) + 1)],
		(power["colour"] as Color).lightened(0.25)
	)


# --- presentation helpers --------------------------------------------------

func _refresh_grit(force: bool) -> void:
	if _grit_label == null:
		return
	if force or not is_equal_approx(_shown_grit, GameState.grit):
		_shown_grit = GameState.grit
		_grit_label.text = "%s Grit" % Num.format(GameState.grit)


## The shop prompt, in the language of whatever the player is holding.
##
## "Tab - Upgrades" is a lie on a phone, and the kind of lie that makes a
## player think the feature is missing.
func _shop_hint(available: bool) -> String:
	if Platform.touch:
		return "Upgrades available" if available else "Upgrades"
	return "Tab  -  Upgrades available" if available else "Tab  -  Upgrades"


func _refresh_best() -> void:
	if _best_label != null:
		_best_label.text = "Best  %s" % _metres(GameState.best_height)


## Floating number anchored to a world position, so "+Grit" appears where the
## boulder actually is rather than in an arbitrary corner.
func _spawn_floater(text: String, world_position: Vector2) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera == null or _floaters == null:
		_spawn_floater_at_centre(text)
		return
	# World to screen in 2D is the canvas transform, which already carries
	# the camera's position and zoom - no projection and no behind-the-camera
	# case to guard, because in two dimensions there is no behind.
	var screen: Vector2 = (
		get_viewport().get_canvas_transform() * world_position
	)
	var bounds: Rect2 = get_viewport().get_visible_rect()
	if not bounds.grow(64.0).has_point(screen):
		_spawn_floater_at_centre(text)
		return
	_add_floater(text, screen)


func _spawn_floater_at_centre(text: String) -> void:
	if _floaters == null:
		return
	var size := _floaters.size
	_add_floater(text, Vector2(size.x * 0.5, size.y * 0.42))


func _add_floater(text: String, at: Vector2) -> void:
	if not Settings.show_damage_numbers:
		return
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.70))
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03))
	label.add_theme_constant_override("outline_size", 5)
	# Two at once - a payout and a milestone - go one above the other.
	for other: Node in _floaters.get_children():
		var there := other as Label
		if there != null and there.modulate.a > 0.5 \
				and absf(there.position.x + 70.0 - at.x) < 130.0 \
				and absf(there.position.y - at.y) < 34.0:
			at.y = there.position.y - 36.0
	label.position = at - Vector2(70.0, 0.0)
	label.custom_minimum_size = Vector2(140.0, 0.0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floaters.add_child(label)

	# Drift up, ease out, fade, then clean up after itself.
	var drift := randf_range(-18.0, 18.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(label, "position", label.position + Vector2(drift, -74.0), 1.15)\
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(label, "modulate:a", 0.0, 1.15)\
		.set_ease(Tween.EASE_IN).set_delay(0.25)
	tw.chain().tween_callback(label.queue_free)


func _do_flash(colour: Color, peak_alpha: float) -> void:
	if _flash == null:
		return
	_flash.color = Color(colour.r, colour.g, colour.b, 0.0)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", peak_alpha, 0.06)
	tw.tween_property(_flash, "color:a", 0.0, 0.45).set_ease(Tween.EASE_OUT)
