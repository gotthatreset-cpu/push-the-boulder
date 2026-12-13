extends Node
## Plays the whole game, fast, and prints a diary: when each zone was reached,
## what it had bought, when it could become a Legend and when it saw the top.
##
##   godot --headless --path . res://scenes/test/full_playthrough.tscn -- \
##       [hours] [metres at which to become a Legend, 0 for never] \
##       [at most this many times] [hold | smart | -] [nopowers]
##
## The player it imagines does nothing clever: every ten seconds it buys the
## cheapest thing it can afford, and takes the best boulder only if asked to.
## It is here to find walls and dead stretches, not a best time.

const STEP := 1.0 / 30.0

var _clock: float = 0.0
var _purchases: int = 0
## How each climb ended, and how many seconds it took.
var _ends: Dictionary = {}
var _climbs: Array[float] = []
var _began: float = 0.0


func _ready() -> void:
	SaveManager.autosave_enabled = false
	Achievements.auto_check = true
	AudioManager.enabled = false
	SaveManager.wipe()
	seed(4)
	var args := OS.get_cmdline_user_args()
	var hours := float(args[0]) if args.size() > 0 else 4.0
	var legend_at := float(args[1]) if args.size() > 1 else 0.0
	var legends := int(args[2]) if args.size() > 2 else 99
	var thumb := args[3] if args.size() > 3 else ""
	if thumb == "hold":
		Input.action_press("push")

	var game := (load("res://scenes/game/game.tscn") as PackedScene).instantiate()
	add_child(game)
	await get_tree().process_frame
	var world := game.get_node("World") as GameWorld
	var weather := game.get_node("ZoneHazards") as ZoneHazards
	var events := game.get_node("RandomEvents") as RandomEvents
	events.reseed(4)
	world.auto_restart = false
	world.powers.cutscenes = false
	world.powers.set_process(false)
	var heroic := not args.has("nopowers")
	# Everything is stepped from here, at whatever speed it will go.
	for node: Node in [world, weather, events]:
		node.set_physics_process(false)
		node.set_process(false)

	var zone := 0
	var lost := 0
	var idle := 0.0
	var last_buy := 0.0
	var worst_wait := 0.0
	var waited_at := 0.0
	var steps := 0
	EventBus.summit_reached.connect(func(_a: float) -> void: _say("SUMMIT"))
	while _clock < hours * 3600.0:
		_clock += STEP
		steps += 1
		GameState.total_play_time = _clock
		world.powers.tick(STEP)
		if GameState.run_active:
			if thumb == "smart":
				# Hurry over old ground, and shove when he stalls.
				if world.pusher.known_ground() > 0.5 or world.boulder.velocity < 0.15:
					Input.action_press("push")
				elif world.boulder.velocity > 0.5:
					Input.action_release("push")
			if heroic and world.pusher.known_ground() < 0.5:
				# On new ground, whatever is ready, the strongest first.
				for i in range(GameState.powers_unlocked.size() - 1, -1, -1):
					if world.powers.use(GameState.powers_unlocked[i]):
						break
			weather._physics_process(STEP)
			events._process(STEP)
			world._physics_process(STEP)
			for rock: Variant in world.hazards._rocks.values():
				if is_instance_valid(rock):
					rock._physics_process(STEP)
			idle = 0.0
		else:
			idle += STEP
			if idle > world.restart_delay:
				lost += 1
				var why := "bar empty" if GameState.ran_dry \
					else "gave up" if GameState.gave_up else "got away"
				_ends[why] = int(_ends.get(why, 0)) + 1
				_climbs.append(_clock - _began)
				_began = _clock
				world.begin_run()

		if steps % 300 == 0:
			var before := _purchases
			_buy_all()
			if _purchases > before:
				if _clock - last_buy > worst_wait:
					worst_wait = _clock - last_buy
					waited_at = last_buy
				last_buy = _clock
			if legend_at > 0.0 and GameState.legend_count < legends \
					and GameState.best_height >= legend_at:
				_say("LEGEND %d, +%d" % [
					GameState.legend_count + 1, Prestige.points_available()])
				Prestige.become_legend()
				world.begin_run()
				zone = 0
			var now := ZoneManager.index_at_height(GameState.best_height)
			if now > zone:
				zone = now
				_say(ZoneManager.zone_name(zone))
		if GameState.at_summit:
			break
		if steps % (1800 if _clock < 700.0 else 54000) == 0:
			_say("...")
		if steps % 3000 == 0:
			# Let freed nodes go and tweens finish.
			await get_tree().process_frame
	_say("end")
	print("lost the boulder %d times; longest with nothing to buy %s, from %s" % [
		lost, Num.format_duration(worst_wait), Num.format_duration(waited_at)])
	var lasted := ""
	for i in range(0, _climbs.size(), 5):
		lasted += " %d" % roundi(_climbs[i])
	print("climbs ended: %s; every fifth lasted, in seconds:%s" % [_ends, lasted])
	print("hero powers won %d, used %d times" % [GameState.powers_unlocked.size(), int(GameState.counter_of("powers_used"))])
	print("achievements %d / %d, stardust %d" % [
		Achievements.earned_count(), Achievements.achievements.size(),
		GameState.lifetime_stardust])
	# Non-zero if the mountain could not be finished, so a script can tell.
	get_tree().quit(0 if GameState.at_summit else 1)


func _buy_all() -> void:
	while true:
		var best := ""
		var price := INF
		for up: Dictionary in UpgradeManager.upgrades:
			var id := String(up["id"])
			if UpgradeManager.can_buy(id) and UpgradeManager.cost_of(id) < price:
				price = UpgradeManager.cost_of(id)
				best = id
		if best.is_empty():
			return
		UpgradeManager.buy(best)
		_purchases += 1


func _say(what: String) -> void:
	print("%8s  %-18s best %6.0f m  now %6.0f m  %4d levels  %9s Grit  %7.1f/s  push x%.1f + %.0f N, needs x%.1f" % [
		Num.format_duration(_clock), what, GameState.best_height,
		GameState.altitude(), UpgradeManager.total_levels(),
		Num.format(GameState.grit), GameState.grit_per_second(),
		GameState.total_push_mult(), GameState.helper_push_force,
		ZoneManager.effort_at_height(GameState.best_height)])
