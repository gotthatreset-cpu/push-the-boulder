extends Node
## Photographs every hero power: its two-second cutscene, then the flight.
##
##   godot --path . res://scenes/test/shoot_powers.tscn -- \
##       <outdir> <width> <height> [--touch-preview]
##
## Never --headless, and point APPDATA at a scratch folder first, like
## shoot_pages.gd.

## Seconds after the button is pressed. The blow lands at about 1.25.
const MOMENTS: Array[float] = [0.35, 0.85, 1.12, 1.32, 1.70, 2.35, 2.8]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var size := Vector2i(int(args[1]), int(args[2]))
	DisplayServer.window_set_size(size)
	get_window().size = size
	GameState.best_height = 1700.0
	CampManager.refresh_unlocks()
	var game := (load("res://scenes/game/game.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(game)
	for _i in 10:
		await get_tree().process_frame
	var world := game.get_node("World") as GameWorld
	for i in HeroPowers.POWERS.size():
		var id := String(HeroPowers.POWERS[i]["id"])
		CampManager.select(i)
		# A different boulder each time: the cutscene draws the one he has.
		GameState.boulder_id = String(
			BoulderCatalog.boulders[i % BoulderCatalog.count()]["id"])
		world.begin_run()
		GameState.power_cooldowns.clear()
		# Some of the others mid-way through recharging, to see the buttons.
		for k in HeroPowers.POWERS.size():
			if k != i and k % 2 == 1:
				GameState.power_cooldowns[HeroPowers.POWERS[k]["id"]] = 14.0 + k * 21.0
		for _i in 40:
			await get_tree().process_frame
		if i == 0:
			await _shot(args[0], "buttons")
		world.powers.use(id)
		var clock := 0.0
		for k in MOMENTS.size():
			while clock < MOMENTS[k]:
				await get_tree().process_frame
				clock += minf(get_process_delta_time(), 0.05)
			await _shot(args[0], "%d_%s_%d" % [i, id, k])
		for _i in 60:
			await get_tree().process_frame
	get_tree().quit()


func _shot(folder: String, label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder, label])
