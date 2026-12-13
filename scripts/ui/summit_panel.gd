class_name SummitPanel
extends CanvasLayer
## The end of the game, and the beginning of it.
##
## Shown once the boulder is standing on the top. "Let it roll" sends it back
## down to the bottom and starts the next climb as a Legend; staying leaves
## him up there with the view.

const SHOW_AFTER := 5.4

var _panel: PanelContainer
var _title: Label
var _words: Label
var _stats: GridContainer
var _roll: Button
var _stay: Button


func _ready() -> void:
	name = "SummitPanel"
	layer = 4  # over the HUD and touch buttons, under the shop and pause menu
	visible = false
	_build()
	UiTheme.apply_to(self)
	get_viewport().size_changed.connect(_fit)
	EventBus.run_ended.connect(_on_run_ended)
	EventBus.run_started.connect(_on_run_started)


func _exit_tree() -> void:
	if EventBus.run_ended.is_connected(_on_run_ended):
		EventBus.run_ended.disconnect(_on_run_ended)
	if EventBus.run_started.is_connected(_on_run_started):
		EventBus.run_started.disconnect(_on_run_started)


func _build() -> void:
	_panel = PanelContainer.new()
	add_child(_panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	_panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	_title = UiTheme.title("The summit")
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_title)
	_words = UiTheme.body("")
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_words)
	column.add_child(UiTheme.rule())
	_stats = GridContainer.new()
	_stats.columns = 2
	_stats.add_theme_constant_override("h_separation", 18)
	column.add_child(_stats)
	column.add_child(UiTheme.rule())

	_roll = _button(column, _on_roll)
	_stay = _button(column, _on_stay)
	_stay.text = "Stay here a while"


func _button(parent: Node, action: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0.0, 54.0)
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.pressed.connect(func() -> void:
		AudioManager.click()
		action.call()
	)
	parent.add_child(button)
	return button


func _on_run_started() -> void:
	visible = false


func _on_run_ended(_peak: float, _grit: float) -> void:
	if not GameState.at_summit:
		return
	await get_tree().create_timer(SHOW_AFTER).timeout
	# Something else may have been chosen in the shop meanwhile.
	if GameState.at_summit and not GameState.run_active:
		open()


func open() -> void:
	_fill()
	visible = true
	_fit()
	_panel.modulate.a = 0.0
	create_tween().tween_property(_panel, "modulate:a", 1.0, 0.6)


func _fill() -> void:
	var times := int(GameState.counter_of("summits"))
	_title.text = "The summit" if times <= 1 else "The summit, again"
	_words.text = (
		"Four thousand metres. There is nothing above you but the sky, and "
		+ "the boulder is finally somewhere it can stay put."
	) if times <= 1 else (
		"The view has not changed. You have. That makes %d times." % times
	)
	for child: Node in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	_row("Time on the mountain", Num.format_duration(GameState.total_play_time))
	_row("Climbed in all", Num.format_height(GameState.lifetime_climbed))
	_row("Runs", Num.format(float(GameState.total_runs)))
	_row("Slips", Num.format(float(GameState.lifetime_slips)))
	_row("Grit earned", Num.format(GameState.lifetime_grit))
	_row("Achievements", "%d of %d" % [
		Achievements.earned_count(), Achievements.achievements.size()])
	_roll.text = "Let it roll - start again as a Legend (+%d)" \
		% Prestige.points_available()


func _row(label: String, value: String) -> void:
	var left := UiTheme.body(label)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats.add_child(left)
	var right := UiTheme.body(value)
	right.add_theme_color_override("font_color", UiTheme.ACCENT)
	right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats.add_child(right)


## In the upper part of the screen, so the flag and the boulder show below it.
func _fit() -> void:
	if not visible:
		return
	var view := get_viewport().get_visible_rect().size
	var wide := minf(view.x - 40.0, 460.0)
	_panel.custom_minimum_size = Vector2(wide, 0.0)
	_panel.size = Vector2(wide, 0.0)
	_panel.reset_size()
	await get_tree().process_frame
	_panel.reset_size()
	var portrait := Platform.is_portrait()
	_panel.position = Vector2(
		(view.x - _panel.size.x) * 0.5 if portrait else view.x - wide - 40.0,
		Platform.inset_top() + 12.0 if portrait \
			else maxf((view.y - _panel.size.y) * 0.4, 12.0)
	)


func _on_stay() -> void:
	visible = false
	var ceremony := get_node_or_null("../Ceremony") as Ceremony
	if ceremony != null:
		ceremony.leave_him_to_it()


func _on_roll() -> void:
	visible = false
	var world := get_tree().get_first_node_in_group("run_controller") as GameWorld
	if world == null:
		Prestige.become_legend()
		return
	await world.roll_it_down()
	Prestige.become_legend()
