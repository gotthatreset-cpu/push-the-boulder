extends Node
## AudioManager - every noise the game makes. Autoloaded as "AudioManager".
##
## Four buses: Master, Music, SFX and Ambience, created in code so there is no
## .tscn or default_bus_layout.res to keep in sync. Settings writes the volume
## sliders straight onto them.
##
## WHAT IS PLAYING WHEN
##
##   Ambience   one looping wind bed, volume and pitch from the zone
##   Music      one looping drone per zone mood, CROSSFADED on a zone change
##   Boulder    one looping rumble, volume and pitch from the rock's speed
##   SFX        a small pool of one-shot players
##
## The three loops are persistent players whose volume is driven every frame;
## everything else is fired and forgotten through play().
##
## WHY A POOL RATHER THAN A PLAYER PER SOUND
##
## Footsteps, impacts and chimes overlap constantly, and creating an
## AudioStreamPlayer per sound would allocate a node several times a second
## forever. Sixteen reused players is plenty - and when they are all busy the
## quietest one is stolen, which is inaudible and never drops an important
## sound for an unimportant one.

const BUS_MASTER := "Master"
const BUS_MUSIC := "Music"
const BUS_SFX := "SFX"
const BUS_AMBIENCE := "Ambience"

const POOL_SIZE := 16

## Seconds to cross from one zone's drone to the next.
const MUSIC_CROSSFADE := 3.5

## Below this the player's breathing is audible; above it they are fine.
const BREATH_RATIO := 0.55

var _pool: Array[AudioStreamPlayer] = []
var _pool_next: int = 0

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_on_a: bool = true
var _music_mood: String = ""
var _music_tween: Tween

var _ambience: AudioStreamPlayer
var _rumble: AudioStreamPlayer

var _boulder: Boulder2D
var _player: Pusher
var _step_timer: float = 0.0
var _breath_timer: float = 0.0
var _breath_in_next: bool = true
var _grunt_cooldown: float = 0.0

## Set false by the test harness. Headless Godot has no audio device, and
## sixteen players trying to start is noise in the log, not a test.
var enabled: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_build_players()

	EventBus.zone_changed.connect(_on_zone_changed)
	EventBus.boulder_impact.connect(_on_impact)
	EventBus.boulder_slipped.connect(_on_slipped)
	EventBus.milestone_reached.connect(_on_milestone)
	EventBus.achievement_unlocked.connect(_on_achievement)
	EventBus.cache_found.connect(_on_cache)
	EventBus.summit_reached.connect(_on_summit)
	EventBus.upgrade_purchased.connect(_on_purchase)
	EventBus.hazard_triggered.connect(_on_hazard)
	EventBus.run_started.connect(_on_run_started)


## Stop playback and let go of the stream references on the way out.
##
## This is worth doing on its own merits - a scene change should not leave
## players holding streams - but it does NOT silence the
## "N ObjectDB instances were leaked at exit" warning, which was why it was
## written. SoundBank caches its streams in a `static var`, and by the time
## this notification arrives the AudioServer still holds the playbacks, so two
## streams and two playbacks are still reported at shutdown.
##
## Left as a known cosmetic issue rather than chased further: it happens only
## as the process ends, the OS reclaims everything, and it has no effect on a
## running game. See docs/STAGE6.md.
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST and what != NOTIFICATION_EXIT_TREE:
		return
	for player: AudioStreamPlayer in _pool:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	for player: AudioStreamPlayer in [_music_a, _music_b, _ambience, _rumble]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	SoundBank.clear_cache()


# ---------------------------------------------------------------------- buses

## Create the three child buses if they are not already there. Done in code
## because a bus layout resource is one more file to drift out of step with
## the names used here.
func _ensure_buses() -> void:
	for bus_name: String in [BUS_MUSIC, BUS_SFX, BUS_AMBIENCE]:
		if AudioServer.get_bus_index(bus_name) != -1:
			continue
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, BUS_MASTER)


## Set a bus's volume from a 0..1 slider. Silence is -80 dB rather than
## linear_to_db(0), which is -inf and makes the mixer unhappy.
func set_bus_volume(bus_name: String, amount: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	var value := clampf(amount, 0.0, 1.0)
	AudioServer.set_bus_mute(index, value <= 0.001)
	AudioServer.set_bus_volume_db(
		index, -80.0 if value <= 0.001 else linear_to_db(value)
	)


func get_bus_volume(bus_name: String) -> float:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return 1.0
	if AudioServer.is_bus_mute(index):
		return 0.0
	return clampf(db_to_linear(AudioServer.get_bus_volume_db(index)), 0.0, 1.0)


# -------------------------------------------------------------------- players

func _build_players() -> void:
	for i: int in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = BUS_SFX
		player.name = "Sfx%d" % i
		add_child(player)
		_pool.append(player)

	_music_a = _make_loop(BUS_MUSIC, "MusicA")
	_music_b = _make_loop(BUS_MUSIC, "MusicB")
	_ambience = _make_loop(BUS_AMBIENCE, "Ambience")
	_rumble = _make_loop(BUS_SFX, "Rumble")

	_ambience.stream = stream_for("wind_light")
	_rumble.stream = stream_for("rumble")


func _make_loop(bus_name: String, node_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus_name
	player.name = node_name
	player.volume_db = -80.0
	add_child(player)
	return player


## RECORDED AUDIO TAKES PRECEDENCE OVER THE SYNTHESISED SET.
##
## Drop a file named after the sound id into assets/audio/sfx/ or
## assets/audio/music/ and it is used instead, with no code change. Anything
## you have not replaced keeps its generated version, so a half-finished
## replacement works - which is what makes it practical to do a few at a time.
##
## .ogg first because that is what Godot imports CC0 packs to most readily;
## .wav second for packs that ship uncompressed.
const AUDIO_DIRS: Array[String] = ["sfx", "music"]
const AUDIO_EXTENSIONS: Array[String] = [".ogg", ".wav"]

var _stream_cache: Dictionary = {}


func stream_for(id: String) -> AudioStream:
	if _stream_cache.has(id):
		return _stream_cache[id]

	var found: AudioStream = null
	for folder: String in AUDIO_DIRS:
		for extension: String in AUDIO_EXTENSIONS:
			var path := "res://assets/audio/%s/%s%s" % [folder, id, extension]
			if ResourceLoader.exists(path):
				found = load(path) as AudioStream
				break
		if found != null:
			break

	if found == null:
		found = SoundBank.get_sound(id)
	_stream_cache[id] = found
	return found


## How many sounds are coming from real recordings rather than the
## synthesiser. Shown on the main menu and used by the tests.
func recorded_count() -> int:
	var count := 0
	for id: String in SoundBank.known_ids():
		for folder: String in AUDIO_DIRS:
			for extension: String in AUDIO_EXTENSIONS:
				if ResourceLoader.exists(
					"res://assets/audio/%s/%s%s" % [folder, id, extension]
				):
					count += 1
					break
	return count


## Fire a one-shot. `volume` is linear 0..1, `pitch` multiplies the rate.
func play(id: String, volume: float = 1.0, pitch: float = 1.0) -> void:
	if not enabled or volume <= 0.001:
		return
	var stream := stream_for(id)
	if stream == null:
		return

	var player := _claim_player()
	player.stream = stream
	player.volume_db = linear_to_db(clampf(volume, 0.001, 1.0))
	player.pitch_scale = clampf(pitch, 0.1, 4.0)
	player.play()


## Round-robin, but skip players that are busy. If every one is busy the
## quietest is stolen - a dropped footstep is better than a dropped chime.
func _claim_player() -> AudioStreamPlayer:
	for i: int in POOL_SIZE:
		var index := (_pool_next + i) % POOL_SIZE
		if not _pool[index].playing:
			_pool_next = (index + 1) % POOL_SIZE
			return _pool[index]

	var quietest := _pool[0]
	for player: AudioStreamPlayer in _pool:
		if player.volume_db < quietest.volume_db:
			quietest = player
	return quietest


func active_voice_count() -> int:
	var count := 0
	for player: AudioStreamPlayer in _pool:
		if player.playing:
			count += 1
	return count


# ---------------------------------------------------------------------- music

func _on_zone_changed(index: int, _zone_name: String) -> void:
	var mood := String(ZoneManager.zone(index).get("mood", "calm"))
	set_music_mood(mood)


## Crossfade to a new drone. Calling it with the mood already playing does
## nothing, which matters because zone_changed fires on every run start.
func set_music_mood(mood: String) -> void:
	if not enabled or mood == _music_mood:
		return
	_music_mood = mood

	var incoming := _music_b if _music_on_a else _music_a
	var outgoing := _music_a if _music_on_a else _music_b
	_music_on_a = not _music_on_a

	incoming.stream = stream_for("music_%s" % mood)
	incoming.volume_db = -80.0
	incoming.play()

	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween().set_parallel(true)
	_music_tween.tween_property(incoming, "volume_db", -9.0, MUSIC_CROSSFADE)
	_music_tween.tween_property(outgoing, "volume_db", -80.0, MUSIC_CROSSFADE)
	_music_tween.chain().tween_callback(outgoing.stop)


func current_music_mood() -> String:
	return _music_mood


# ------------------------------------------------------- per-frame mix

func _process(delta: float) -> void:
	if not enabled:
		return
	_find_actors()
	_update_ambience()
	_update_rumble()
	_update_player_sounds(delta)


func _find_actors() -> void:
	if _boulder == null or not is_instance_valid(_boulder):
		var boulders := get_tree().get_nodes_in_group("boulder")
		_boulder = boulders[0] as Boulder2D if not boulders.is_empty() else null
	if _player == null or not is_instance_valid(_player):
		var players := get_tree().get_nodes_in_group("player")
		_player = players[0] as Pusher if not players.is_empty() else null


## Wind gets louder and higher as you climb, and the heavy bed takes over in
## the zones that have real wind in them.
func _update_ambience() -> void:
	var zone := ZoneManager.current()
	var wind: Dictionary = zone.get("wind", {})
	var strength := float(wind.get("strength", 0.0))

	var wanted := "wind_heavy" if strength > 3000.0 else "wind_light"
	var stream := stream_for(wanted)
	if _ambience.stream != stream:
		_ambience.stream = stream
		_ambience.play()
	elif not _ambience.playing:
		_ambience.play()

	# Space has no atmosphere, so no wind at all - which is a far better way
	# to say "you are in space" than any amount of extra noise.
	var target := 0.0
	if float(zone.get("gravity_scale", 1.0)) > 0.6:
		target = lerpf(0.10, 0.75, clampf(strength / 5400.0, 0.0, 1.0))

	_ambience.volume_db = lerpf(
		_ambience.volume_db,
		-80.0 if target <= 0.001 else linear_to_db(target),
		0.04
	)


## The boulder's rumble, from how fast it is actually rolling.
func _update_rumble() -> void:
	if _boulder == null or not GameState.run_active:
		_rumble.volume_db = lerpf(_rumble.volume_db, -80.0, 0.1)
		return

	var speed := absf(_boulder.velocity)
	var loudness := clampf(inverse_lerp(0.25, 6.0, speed), 0.0, 1.0)

	# Mud muffles it; ice makes it sing.
	var surface := _boulder.surface()
	if surface == "mud":
		loudness *= 0.45
	elif surface == "ice":
		loudness *= 1.15

	if not _rumble.playing:
		_rumble.play()
	_rumble.volume_db = lerpf(
		_rumble.volume_db,
		-80.0 if loudness <= 0.01 else linear_to_db(clampf(loudness * 0.7, 0.001, 1.0)),
		0.18
	)
	# Pitch with speed, so a runaway rock is unmistakable without looking.
	_rumble.pitch_scale = lerpf(0.72, 1.45, clampf(speed / 9.0, 0.0, 1.0))


## Footsteps and breathing. Both are driven off the player's own state rather
## than a timer, so they stay in step with what you are doing.
func _update_player_sounds(delta: float) -> void:
	if _player == null or not GameState.run_active:
		return

	_grunt_cooldown = maxf(0.0, _grunt_cooldown - delta)

	# --- footsteps ---
	# The climber walks with the rock, so the rock's speed IS the walk speed.
	var speed := absf(_boulder.velocity) if _boulder != null else 0.0
	if speed > 0.4:
		# Stride length, not a fixed interval: walk faster, step faster.
		_step_timer -= delta * speed
		if _step_timer <= 0.0:
			_step_timer = 1.5
			play(_step_sound(), 0.32, randf_range(0.92, 1.08))
	else:
		_step_timer = minf(_step_timer, 0.3)

	# --- breathing ---
	var stamina := _player.stamina_ratio()
	_breath_timer -= delta
	if _breath_timer <= 0.0:
		# Harder work, faster breathing - from 4 s at rest to 1.1 s spent.
		var interval := lerpf(1.1, 4.0, stamina)
		if _player.is_pushing():
			interval *= 0.7
		_breath_timer = interval
		var effort := 1.0 - stamina
		play(
			"breath_in" if _breath_in_next else "breath_out",
			lerpf(0.08, 0.42, effort),
			lerpf(1.0, 1.15, effort)
		)
		_breath_in_next = not _breath_in_next

	# --- grunts, while actually straining ---
	if _player.is_pushing() and stamina < BREATH_RATIO and _grunt_cooldown <= 0.0:
		if randf() < delta * 0.8:
			_grunt_cooldown = randf_range(1.4, 3.2)
			play(
				"grunt_hard" if stamina < 0.25 else "grunt_light",
				lerpf(0.22, 0.5, 1.0 - stamina),
				randf_range(0.9, 1.1)
			)


## Which footstep sample the ground calls for. Surface beats zone: standing on
## ice in the Glacier should sound like ice, not like snow.
func _step_sound() -> String:
	if _boulder != null:
		match _boulder.surface():
			"ice":
				return "step_ice"
			"mud":
				return "step_mud"

	match String(ZoneManager.current().get("id", "")):
		"meadow":
			return "step_grass"
		"forest":
			return "step_dirt"
		"snowline", "glacier":
			return "step_snow"
		_:
			return "step_rock"


# ------------------------------------------------------------------ listeners

func _on_run_started() -> void:
	_step_timer = 0.0
	_breath_timer = 0.5


func _on_impact(speed: float, _world_position: Vector2) -> void:
	var hardness := clampf(inverse_lerp(3.0, 12.0, speed), 0.0, 1.0)
	play(
		"impact_hard" if hardness > 0.5 else "impact_soft",
		lerpf(0.25, 0.8, hardness),
		randf_range(0.9, 1.1)
	)


func _on_slipped(severity: float) -> void:
	play("slip", clampf(0.3 + severity * 0.5, 0.0, 1.0), randf_range(0.95, 1.1))


func _on_milestone(_height: float) -> void:
	play("chime_good", 0.45)


func _on_achievement(_id: String, _name: String, _desc: String) -> void:
	play("chime_good", 0.5, 1.12)


func _on_cache(_stardust: int, _world_position: Vector2) -> void:
	play("chime_cache", 0.5)


func _on_summit(_altitude: float) -> void:
	play("chime_great", 0.85)


func _on_purchase(_id: String, _level: int) -> void:
	play("purchase", 0.4)


func _on_hazard(hazard_name: String, _world_position: Vector2) -> void:
	if hazard_name == "lightning":
		play("thunder", 0.8, randf_range(0.9, 1.05))
	elif hazard_name == "wind_gust":
		play("wind_heavy", 0.35, randf_range(0.85, 1.0))


## UI sounds, called directly by the menus rather than through a signal -
## there is no reason for a button click to be a global event.
func click() -> void:
	play("ui_click", 0.3)


func hover() -> void:
	play("ui_hover", 0.12)
