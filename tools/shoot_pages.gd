extends Node
## Photographs every screen in the game at one window size, so a layout change
## can be looked at everywhere it lands rather than on the one screen it was
## made for.
##
##   godot --path . res://scenes/test/shoot_pages.tscn -- \
##       <outdir> <width> <height> [--touch-preview] [--notch]
##
## Run as a scene and never --headless, for the reasons in shoot.gd. It plays
## on whatever save it finds, so point APPDATA at a scratch folder first.

const MENU := "res://scenes/ui/main_menu.tscn"
const WORLD := "res://scenes/game/game.tscn"

var _out: String = "."


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	_out = args[0]
	var size := Vector2i(int(args[1]), int(args[2]))
	DisplayServer.window_set_size(size)
	get_window().size = size
	await _frames(4)

	GameState.grit = 48250.0
	GameState.best_height = 162.0
	GameState.total_runs = 4

	var menu := await _open(MENU)
	await _shot("menu")
	menu._show_settings()
	await _shot("menu_settings")
	menu._show_slots()
	await _shot("menu_saves")
	menu.queue_free()
	await _frames(2)

	var game := await _open(WORLD)
	await _frames(150)
	await _shot("game")
	EventBus.achievement_unlocked.emit("", "Thin Air", "Reach the Snowline at 350 m.")
	await _frames(40)
	await _shot("toast")

	var pause := game.get_node("PauseMenu")
	pause.open()
	await _frames(30)
	await _shot("pause")
	pause._show_settings()
	await _shot("pause_settings")
	pause.close()

	var shop := game.get_node("Shop")
	shop.open()
	await _frames(30)
	for tab: String in shop._tab_buttons:
		shop._select_tree(tab)
		await _shot("shop_" + tab.trim_prefix("@"))
	shop._select_tree("@cosmetics")
	for id: String in ["cape_red", "cape_star", "hat_crown"]:
		shop._mirror.try_on(Cosmetics.definition(id))
		(shop._rows_box.get_parent() as ScrollContainer).scroll_vertical = 500
		await _frames(20)
		await _shot("try_" + id)
	shop.close()
	await _frames(2)

	# One of each zone, begun at its own camp, so the trees, mud and ice are
	# the ones that stretch of hill really has. Dressed up, to see the gloves.
	GameState.best_height = 3900.0
	CampManager.refresh_unlocks()
	GameState.stardust = 999
	for id: String in ["gloves_gilded", "trail_embers"]:
		Cosmetics.buy(id)
		Cosmetics.equip(id)
	var world := game.get_node("World")
	for camp in CampManager.count():
		CampManager.select(camp)
		world.begin_run()
		await _frames(120)
		await _shot("zone_%d" % camp)

	# Dressed up, two or three different ways.
	GameState.stardust = 999
	for wanted: Array in [
		["outfit_red", "hat_viking", "cape_royal", 0], ["outfit_rainbow", "hat_crown", "cape_red", 3],
		["outfit_gold", "hat_halo", "cape_blue", 5], ["outfit_white", "hat_wizard", "cape_star", 7],
	]:
		for id: String in wanted.slice(0, 3):
			Cosmetics.buy(id)
			Cosmetics.equip(id)
		CampManager.select(wanted[3])
		world.begin_run()
		await _frames(140)
		await _shot("look_%d" % wanted[3])

	# Each boulder, in a zone that shows it off.
	for wanted: Array in [["marble", 1], ["gold", 2], ["crystal", 5], ["meteorite", 7]]:
		CampManager.select(wanted[1])
		GameState.boulder_id = wanted[0]
		world.begin_run()
		await _frames(140)
		await _shot("boulder_" + String(wanted[0]))
	GameState.boulder_id = "granite"

	# And the things lying in the way, which a camp may not start beside.
	for wanted: Array in [["mud", 1], ["ice", 4], ["cache", 4]]:
		CampManager.select(wanted[1])
		world.begin_run()
		await _frames(2)
		var index := int(world.boulder.distance / world.slope.segment_length) + 2
		var at := -1.0
		while at < 0.0:
			for h: Dictionary in world.hazards.hazards_for_segment(index):
				if String(h["kind"]) == wanted[0]:
					at = float(h.get("at", h.get("from", -1.0)))
			index += 1
		world.boulder.distance = at - 4.2
		world.climber.distance = world.boulder.distance - 2.2
		world._camera_at = world._camera_target()
		await _frames(45)
		await _shot("thing_" + String(wanted[0]))

	GameState.end_run(Vector2.ZERO)
	await _frames(40)
	await _shot("run_end")

	# The top, from a few metres short of it, and then giving it all up.
	world.auto_restart = false
	GameState.best_height = 3990.0
	for up: Dictionary in UpgradeManager.upgrades:
		UpgradeManager._levels[String(up["id"])] = int(up["max_level"])
	UpgradeManager.recompute()
	GameState.legend_push_mult = 40.0
	GameState.resume_altitude = 3996.0
	world.begin_run()
	while not GameState.at_summit:
		await _frames(1)
	for k in 4:
		await _seconds([0.5, 1.2, 1.5, 2.6][k])
		await _shot("summit_%d" % k)
	(game.get_node("SummitPanel") as SummitPanel)._on_roll()
	for k in 6:
		await _seconds([1.5, 2.4, 0.5, 0.7, 1.0, 1.6][k])
		await _shot("legend_%d" % k)
	get_tree().quit()


func _open(path: String) -> Node:
	var scene := (load(path) as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(scene)
	await _frames(6)
	return scene


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _seconds(count: float) -> void:
	await get_tree().create_timer(count).timeout


func _shot(label: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, label])
