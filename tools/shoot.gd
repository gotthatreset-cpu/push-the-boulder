extends Node
## Screenshots the running game to a PNG, so a layout can be LOOKED at
## instead of reasoned about.
##
## Run it as a SCENE, never with --script:
##
##   godot --path . res://scenes/test/shoot.tscn -- \
##       out.png [frames] [grit] [width] [height] [altitude]
##
## --script does not register autoloads in this project, and every autoload
## from GameState to UiTheme would be missing. That mistake has been made here
## before; the whole test suite is scenes for the same reason.
##
## Also do NOT pass --headless. The headless display driver draws nothing and
## the PNG comes out blank. It opens a real window for a second or two.
##
## `grit` seeds GameState.grit, because an upgrade row with nothing
## affordable looks the same whether or not the affordability code works.

const WORLD := "res://scenes/game/game.tscn"
const DEFAULT_FRAMES := 150


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "shot.png"
	var frames: int = int(args[1]) if args.size() > 1 else DEFAULT_FRAMES
	var grit: float = float(args[2]) if args.size() > 2 else -1.0
	# Godot's own --resolution is ignored here, so the window is resized
	# directly. The project stretches canvas_items with aspect "expand", so
	# the LOGICAL viewport changes shape with the window: a portrait window
	# really does give the UI less width to work with, and that is the only
	# way to see whether the bottom row survives a phone.
	if args.size() > 4:
		var size := Vector2i(int(args[3]), int(args[4]))
		DisplayServer.window_set_size(size)
		get_window().size = size
		await get_tree().process_frame

	var packed := load(WORLD) as PackedScene
	if packed == null:
		printerr("could not load ", WORLD)
		get_tree().quit(1)
		return
	# Deferred, and then waited for: the root is still setting up its own
	# children during our _ready, and a plain add_child() there fails with
	# "Parent node is busy setting up children" and silently gives a blank
	# screenshot.
	get_tree().root.add_child.call_deferred(packed.instantiate())
	await get_tree().process_frame

	if grit >= 0.0:
		GameState.grit = grit
		# The row repaints off this signal rather than polling every frame.
		EventBus.stats_recomputed.emit()

	# Optional sixth argument: pretend the climb began this high up, so a
	# screenshot can show a zone other than the one at the foot of the
	# mountain. ZoneManager keys off GameState.altitude(), so moving the
	# start and re-emitting the height is enough to repaint the whole zone.
	# Only the PALETTE moves - the hill under the boulder is still the
	# geometry of the bottom - but the palette is exactly what a scatter,
	# sky or zone-colour change needs looking at, and faking it here beats
	# idling a run for twenty minutes to reach the snowline.
	if args.size() > 5:
		GameState.run_start_altitude = float(args[5])
		EventBus.height_changed.emit(GameState.current_height)

	await _settle(frames)
	_dump_controls()

	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(out)
	if err != OK:
		printerr("save failed: ", err)
		get_tree().quit(1)
		return
	print("wrote %s (%dx%d)" % [out, image.get_width(), image.get_height()])
	get_tree().quit()


## Where every Control in the HUD actually ended up. A Control that is not
## on screen is usually sized (0, 0) or parked off the edge, and neither is
## visible in a screenshot - the picture just looks like the thing is absent.
func _dump_controls() -> void:
	var hud := get_tree().root.find_child("HUD", true, false)
	if hud == null:
		print("no HUD found")
		return
	print("--- HUD controls ---")
	_dump_node(hud, 0)


func _dump_node(node: Node, depth: int) -> void:
	var control := node as Control
	if control != null:
		print("%s%s  vis=%s  rect=%s  min=%s" % [
			"  ".repeat(depth), node.name, control.visible,
			control.get_global_rect(), control.custom_minimum_size,
		])
	elif depth == 0:
		print("%s (%s)" % [node.name, node.get_class()])
	for child in node.get_children():
		_dump_node(child, depth + 1)


func _settle(frames: int) -> void:
	# The camera lerps into place and the upgrade row fills in only after
	# UpgradeManager has recomputed, so give it real frames.
	for _i in frames:
		await get_tree().process_frame
	# One more AFTER the draw, or the texture read back is the frame before
	# the one that was just composed.
	await RenderingServer.frame_post_draw
