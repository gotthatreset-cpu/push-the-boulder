extends Node
## AudioManager - every noise the game makes. Autoloaded as "AudioManager".
##
## Four buses: Master, Music, SFX and Ambience, created in code so there is no
## .tscn or default_bus_layout.res to keep in sync. Settings writes the volume
## sliders straight onto them.
##
## WHAT IS PLAYING WHEN
##
##   Ambience   one looping wind bed, volume and pitch from the zone, and
##              one more on top where there is something to hear: birds in the
##              Meadow, rain in the Forest, the flag at the top
##   Music      one looping drone per zone mood, CROSSFADED on a zone change
##   Boulder    one looping rumble, volume and pitch from the rock's speed
##   SFX        a small pool of one-shot players
##
## The loops are persistent players whose volume is driven every frame;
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

## Sounds that exist only as recordings. SoundBank has no synthesised version of
## these, so without the file they are silence rather than a warning.
const RECORDED_ONLY: Array[String] = [
	"birds", "rain", "flag", "wind_gust", "sheep", "rock_release", "rock_hit",
	"climb_lost", "climb_empty", "legend", "second_wind", "camp_open",
]

## Piano cues never fall on top of each other: a milestone, a camp and an
## achievement can all come in the same second, and three runs at once is a
## mess. The later one is dropped unless it matters more.
const CUE_GAP_MSEC := 1100

## Footsteps stop getting closer together here. He runs over old ground at
## eight metres a second, which at one sound a stride is a drum roll.
const STEP_GAP := 0.24

## All of them under the music, which plays at -9.
const SURROUNDINGS_DB := { "birds": -6.0, "rain": -11.0, "flag": -10.0 }

## Seconds between bleats, once there is a goat.
const SHEEP_GAP := Vector2(50.0, 130.0)

var _pool: Array[AudioStreamPlayer] = []
var _pool_next: int = 0

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_on_a: bool = true
var _music_mood: String = ""
var _music_tween: Tween

var _ambience: AudioStreamPlayer
var _surroundings: AudioStreamPlayer
var _rumble: AudioStreamPlayer

var _boulder: Boulder2D
var _player: Pusher
var _step_timer: float = 0.0
var _breath_timer: float = 0.0
var _breath_in_next: bool = true
var _grunt_cooldown: float = 0.0
var _sheep_timer: float = 40.0
var _rock_check: float = 0.0
## Loose rocks already heard setting off, by instance id.
var _rocks_heard: Dictionary = {}
var _last_cue: int = -100000
var _last_cue_weight: int = 0
var _last_purchase: int = 0
var _last_variant: Dictionary = {}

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
	EventBus.run_ended.connect(_on_run_ended)
	EventBus.became_legend.connect(_on_became_legend)
	EventBus.second_wind_triggered.connect(_on_second_wind)
	EventBus.camp_unlocked.connect(_on_camp_unlocked)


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
	for player: AudioStreamPlayer in [
		_music_a, _music_b, _ambience, _surroundings, _rumble
	]:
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
	_surroundings = _make_loop(BUS_AMBIENCE, "Surroundings")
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
## <id>_2.ogg, <id>_3.ogg and so on are more takes of the same sound. play()
## picks one at random and never the same one twice running, which is what
## stops footsteps sounding like a machine.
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

	if found == null and not RECORDED_ONLY.has(_base_id(id)):
		found = SoundBank.get_sound(id)
	_stream_cache[id] = found
	return found


## "step_snow_3" -> "step_snow".
static func _base_id(id: String) -> String:
	var tail := id.get_slice("_", id.get_slice_count("_") - 1)
	return id.trim_suffix("_" + tail) if tail.is_valid_int() else id


var _takes: Dictionary = {}

## How many recorded takes there are of a sound. At least 1.
func takes_of(id: String) -> int:
	if not _takes.has(id):
		var count := 1
		while _is_recorded("%s_%d" % [id, count + 1]):
			count += 1
		_takes[id] = count
	return _takes[id]


func _is_recorded(id: String) -> bool:
	for folder: String in AUDIO_DIRS:
		for extension: String in AUDIO_EXTENSIONS:
			if ResourceLoader.exists(
				"res://assets/audio/%s/%s%s" % [folder, id, extension]
			):
				return true
	return false


## The id of one take, never the one it gave last time.
func _pick_take(id: String) -> String:
	var count := takes_of(id)
	if count < 2:
		return id
	var last := int(_last_variant.get(id, 0))
	var pick := randi_range(1, count - 1)
	if pick >= last and last > 0:
		pick += 1
	_last_variant[id] = pick
	return id if pick == 1 else "%s_%d" % [id, pick]


## How many sounds are coming from real recordings rather than the
## synthesiser. Shown on the main menu and used by the tests.
func recorded_count() -> int:
	var count := 0
	for id: String in SoundBank.known_ids() + RECORDED_ONLY:
		if _is_recorded(id):
			count += 1
	return count


## Fire a one-shot. `volume` is linear 0..1, `pitch` multiplies the rate.
func play(id: String, volume: float = 1.0, pitch: float = 1.0) -> void:
	if not enabled or volume <= 0.001:
		return
	var stream := stream_for(_pick_take(id))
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
	_update_surroundings()
	_update_rumble()
	_update_player_sounds(delta)
	_update_rocks(delta)
	_update_sheep(delta)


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


## What there is to hear here besides the wind, or "".
func _wanted_surroundings() -> String:
	if GameState.at_summit:
		return "flag"
	var zone := ZoneManager.current()
	var falling: Dictionary = zone.get("weather", {})
	if String(falling.get("kind", "none")) == "rain":
		return "rain"
	return "birds" if String(zone.get("id", "")) == "meadow" else ""


## Fades out whatever is playing before the next one fades in.
func _update_surroundings() -> void:
	var wanted := _wanted_surroundings()
	var stream := stream_for(wanted) if wanted != "" else null
	var playing_it := stream != null and _surroundings.stream == stream
	_surroundings.volume_db = lerpf(
		_surroundings.volume_db,
		float(SURROUNDINGS_DB.get(wanted, -8.0)) if playing_it else -80.0, 0.02)
	if playing_it:
		if not _surroundings.playing:
			_surroundings.play()
	elif _surroundings.volume_db < -50.0 or not _surroundings.playing:
		_surroundings.stop()
		_surroundings.stream = stream
		_surroundings.volume_db = -40.0


## Loose rocks say so as they set off, which is the moment you can still do
## something about it. They announce it nowhere, so look.
func _update_rocks(delta: float) -> void:
	_rock_check -= delta
	if _rock_check > 0.0:
		return
	_rock_check = 0.2
	var still_there: Dictionary = {}
	for rock: Node in get_tree().get_nodes_in_group("rolling_rock"):
		if rock.get("released") != true:
			continue
		var id := rock.get_instance_id()
		still_there[id] = true
		if not _rocks_heard.has(id):
			play("rock_release", 0.32, randf_range(0.92, 1.08))
	_rocks_heard = still_there


func _update_sheep(delta: float) -> void:
	if not GameState.run_active or UpgradeManager.level_of("help_goat") <= 0:
		return
	_sheep_timer -= delta
	if _sheep_timer <= 0.0:
		_sheep_timer = randf_range(SHEEP_GAP.x, SHEEP_GAP.y)
		play("sheep", 0.2, randf_range(0.94, 1.06))


## The boulder's rumble, from how fast it is actually rolling.
func _update_rumble() -> void:
	# Run or no run: when it gets away it rolls off down the hill.
	if _boulder == null:
		_rumble.volume_db = lerpf(_rumble.volume_db, -80.0, 0.1)
		return

	var speed := absf(_boulder.velocity)
	# Not in a straight line, or an ordinary climb at a metre a second is
	# silent and only a runaway is heard.
	var loudness := pow(clampf(inverse_lerp(0.15, 6.0, speed), 0.0, 1.0), 0.6)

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
			_step_timer = maxf(1.5, speed * STEP_GAP)
			play(_step_sound(), 0.32, randf_range(0.92, 1.08))
	else:
		_step_timer = minf(_step_timer, 0.3)

	# --- breathing ---
	var stamina := _player.stamina_ratio()
	_breath_timer -= delta
	if _breath_timer <= 0.0 and stamina < BREATH_RATIO:
		# Harder work, faster breathing - but only once he is short of it. At
		# every level of stamina, all the time, it was the loudest thing on the
		# mountain.
		var interval := lerpf(1.5, 3.6, stamina / BREATH_RATIO)
		if _player.is_pushing():
			interval *= 0.7
		_breath_timer = interval
		var effort := 1.0 - stamina
		play(
			"breath_in" if _breath_in_next else "breath_out",
			lerpf(0.02, 0.26, effort),
			lerpf(0.96, 1.06, effort)
		)
		_breath_in_next = not _breath_in_next

	# --- grunts, while actually straining ---
	if _player.is_pushing() and stamina < BREATH_RATIO and _grunt_cooldown <= 0.0:
		if randf() < delta * 0.25:
			_grunt_cooldown = randf_range(6.0, 14.0)
			play(
				"grunt_hard" if stamina < 0.25 else "grunt_light",
				lerpf(0.08, 0.22, 1.0 - stamina),
				randf_range(0.92, 1.04)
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


## A piano cue. `weight` decides which of two that collide is heard.
func _cue(id: String, volume: float, weight: int = 0, pitch: float = 1.0) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_cue < CUE_GAP_MSEC and weight <= _last_cue_weight:
		return
	_last_cue = now
	_last_cue_weight = weight
	play(id, volume, pitch)


func _on_milestone(_height: float) -> void:
	_cue("chime_good", 0.45, 1)


func _on_achievement(_id: String, _name: String, _desc: String) -> void:
	_cue("chime_good", 0.4, 0, 1.122)


func _on_cache(_stardust: int, _world_position: Vector2) -> void:
	_cue("chime_cache", 0.45, 1)


func _on_camp_unlocked(_index: int, _camp_name: String) -> void:
	_cue("camp_open", 0.5, 2)


func _on_second_wind() -> void:
	_cue("second_wind", 0.5, 2)


func _on_summit(_altitude: float) -> void:
	_cue("chime_great", 0.85, 4)


func _on_became_legend(_count: int, _points: int) -> void:
	_cue("legend", 0.8, 5)


## Heard again and again, so it is a sigh and not a fanfare. Running out is a
## longer fall than being beaten by the rock.
func _on_run_ended(_peak_height: float, _grit: float) -> void:
	if GameState.at_summit:
		return
	if GameState.get("ran_dry") == true:
		play("breath_out", 0.3, 0.9)
		_cue("climb_empty", 0.32, 3)
	else:
		_cue("climb_lost", 0.32, 3)


## Buying as many as you can afford is dozens of these in one frame.
func _on_purchase(_id: String, _level: int) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_purchase < 70:
		return
	_last_purchase = now
	play("purchase", 0.4)


func _on_hazard(hazard_name: String, _world_position: Vector2) -> void:
	if hazard_name == "lightning":
		play("thunder", 0.8, randf_range(0.9, 1.05))
	elif hazard_name == "wind_gust":
		# Its own sound, not the wind_heavy bed: that one loops, so every gust
		# took a player from the pool and never gave it back.
		play("wind_gust", 0.5, randf_range(0.88, 1.05))
	elif hazard_name == "rolling_rock":
		play("rock_hit", 0.4, randf_range(0.92, 1.06))


## UI sounds, called directly by the menus rather than through a signal -
## there is no reason for a button click to be a global event.
func click() -> void:
	play("ui_click", 0.3)


func hover() -> void:
	play("ui_hover", 0.12)
