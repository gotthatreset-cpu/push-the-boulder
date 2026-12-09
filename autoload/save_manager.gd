extends Node
## SaveManager - JSON persistence with a rotating backup.
## Autoloaded as "SaveManager", last, so GameState and UpgradeManager both
## exist and are at their defaults before the load lands on top of them.
##
## WHY THREE FILES
##
## An incremental game's save is the player's entire investment, and the most
## likely moment to lose it is a crash or a power cut *during the write* - the
## old file is already gone and the new one is half a file. So a write is:
##
##   1. serialise and write to save_new.json
##   2. read save_new.json back and re-parse it   <- the real check
##   3. delete save_backup.json
##   4. rename save.json      -> save_backup.json
##   5. rename save_new.json  -> save.json
##
## Interrupted at any step, at least one of save.json / save_backup.json is a
## complete, parseable file. Step 2 matters more than it looks: it is the only
## thing that catches a full disk, which otherwise produces a truncated file
## and no error at all.
##
## Loading tries save.json, then save_backup.json, and only then gives up and
## starts a fresh game. It never deletes a file it could not read - a save that
## this build cannot parse may be readable by the next one, and silently
## destroying it is unforgivable.

## SAVE SLOTS
##
## Each slot is its own set of three files in user://saves/, so the rotation
## scheme below is per-slot and one slot can never damage another.
##
## The slot a player last used is remembered in a tiny separate file, so
## launching the game continues what they were doing rather than asking every
## time. It lives apart from the saves themselves for the same reason settings
## do: it describes this installation, not a playthrough.
const SLOT_COUNT := 5
const SAVE_DIR := "user://saves"
const LAST_SLOT_PATH := "user://last_slot.txt"

## Which slot is live. Everything below reads this.
var slot: int = 0


func save_path(for_slot: int = -1) -> String:
	return "%s/slot_%d.json" % [SAVE_DIR, _slot_or_current(for_slot)]


func backup_path(for_slot: int = -1) -> String:
	return "%s/slot_%d_backup.json" % [SAVE_DIR, _slot_or_current(for_slot)]


func temp_path(for_slot: int = -1) -> String:
	return "%s/slot_%d_new.json" % [SAVE_DIR, _slot_or_current(for_slot)]


func _slot_or_current(for_slot: int) -> int:
	return clampi(slot if for_slot < 0 else for_slot, 0, SLOT_COUNT - 1)

## The brief asks for an autosave every 30 seconds.
const AUTOSAVE_INTERVAL := 30.0

## OFFLINE PROGRESS, as the brief specifies: at most 8 hours, at half rate.
##
## The cap is the important half. Without it, a player who comes back after a
## fortnight gets a fortnight of income at once, which skips several hours of
## the game they were presumably enjoying. The half rate exists so that playing
## is always better than not playing.
const OFFLINE_CAP_SECONDS := 8 * 60 * 60
const OFFLINE_EFFICIENCY := 0.5

## What the last load awarded, so the HUD can tell the player about it.
var last_offline_grit: float = 0.0
var last_offline_seconds: int = 0
var last_offline_capped: bool = false

## Set false by the test harness so a headless run cannot stamp on a real
## player's save file.
var autosave_enabled: bool = true

var last_save_unix: int = 0
var last_load_was_backup: bool = false
var last_error: String = ""

var _timer: float = 0.0
var _saved_on_exit: bool = false


func _ready() -> void:
	# Autoloads receive the window's close request, which is the only reliable
	# hook for "the player clicked the X" on desktop.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_dir()
	_recall_slot()
	_migrate_legacy_save()
	load_game()
	EventBus.run_ended.connect(_on_run_ended)


## Move a pre-slots save (user://save.json) into slot 0.
##
## Anyone who played the build before save slots existed has their progress in
## the old location. Silently abandoning it would look exactly like the update
## having eaten their game.
func _migrate_legacy_save() -> void:
	const LEGACY := "user://save.json"
	const LEGACY_BACKUP := "user://save_backup.json"
	if not FileAccess.file_exists(LEGACY) or FileAccess.file_exists(save_path(0)):
		return

	var pairs := [[LEGACY, save_path(0)], [LEGACY_BACKUP, backup_path(0)]]
	for pair: Array in pairs:
		if not FileAccess.file_exists(pair[0]):
			continue
		var source := FileAccess.open(pair[0], FileAccess.READ)
		if source == null:
			continue
		var text := source.get_as_text()
		source.close()
		var target := FileAccess.open(pair[1], FileAccess.WRITE)
		if target != null:
			target.store_string(text)
			target.close()
	# The originals are left alone. If this build turns out to be the problem,
	# the old save is still exactly where it was.
	print("SaveManager: migrated a pre-slots save into slot 1")


func _process(delta: float) -> void:
	if not autosave_enabled:
		return
	_timer += delta
	if _timer >= AUTOSAVE_INTERVAL:
		_timer = 0.0
		save_game()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE:
			_save_on_exit()

		# ON iOS NEITHER OF THE ABOVE EVER ARRIVES.
		#
		# An app that is swiped away or killed under memory pressure is
		# suspended first and terminated later, without a close request and
		# without its tree being torn down. Relying on those two meant a
		# phone player lost up to thirty seconds of Grit every time they
		# switched apps - and worse, lost the timestamp that offline progress
		# is measured from, so the eight hours they were away paid nothing.
		#
		# APPLICATION_PAUSED is the last moment the app is guaranteed to be
		# able to write. Save there, every time, and clear the exit guard so
		# the real exit can still save again later.
		# APPLICATION_PAUSED is the iOS/Android suspend. FOCUS_OUT also fires
		# when the app is merely covered - by the app switcher, a call, or
		# Control Centre - which on iOS is often the last event before a
		# suspend that never sends anything else. Saving on both costs one
		# write and closes the gap.
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_save_on_background()

		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_on_resumed()


## Backgrounded: write now, while we still can.
func _save_on_background() -> void:
	if not autosave_enabled:
		return
	if not is_instance_valid(GameState) or not is_instance_valid(UpgradeManager):
		return
	_timer = 0.0
	save_game()


## Back in the foreground. The autosave clock restarts from here; the player
## may have been away for hours and the next write should not be instant.
func _on_resumed() -> void:
	_timer = 0.0
	# A suspended app can be terminated without warning, so the exit guard is
	# cleared: the next background or close must be free to save again.
	_saved_on_exit = false


func _save_on_exit() -> void:
	if _saved_on_exit or not autosave_enabled:
		return
	# EXIT_TREE arrives during teardown, by which point a sibling autoload may
	# already be gone. WM_CLOSE_REQUEST (the normal quit path) always arrives
	# first and while everything is still alive, so this guard only ever bites
	# on an abnormal shutdown - where skipping the save is the right answer.
	if not is_instance_valid(GameState) or not is_instance_valid(UpgradeManager):
		return
	_saved_on_exit = true
	save_game()


## A run ending is the single most valuable moment to persist - it is when
## Grit changes by the largest amount - so it gets a save regardless of where
## the 30-second timer happens to be.
func _on_run_ended(_peak: float, _earned: float) -> void:
	if autosave_enabled:
		_timer = 0.0
		save_game()


# -------------------------------------------------------------------- writing

func save_game() -> bool:
	var payload := {
		"version": GameState.SAVE_VERSION,
		"saved_unix": int(Time.get_unix_time_from_system()),
		"state": GameState.to_dict(),
		"upgrades": UpgradeManager.to_dict(),
		"achievements": Achievements.to_dict(),
		"cosmetics": Cosmetics.to_dict(),
	}

	var text := JSON.stringify(payload, "\t")

	_ensure_dir()
	var temp := temp_path()
	var live := save_path()
	var backup := backup_path()

	var out := FileAccess.open(temp, FileAccess.WRITE)
	if out == null:
		return _write_failed("cannot open %s (%s)"
				% [temp, error_string(FileAccess.get_open_error())])
	out.store_string(text)
	out.close()

	# Read it back. This is what catches a disk that accepted the write and
	# then quietly dropped half of it.
	var check := FileAccess.open(temp, FileAccess.READ)
	if check == null:
		return _write_failed("wrote %s but cannot reopen it" % temp)
	var written := check.get_as_text()
	check.close()
	if JSON.parse_string(written) == null:
		return _write_failed("%s did not survive a read-back" % temp)

	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return _write_failed("cannot open %s" % SAVE_DIR)

	# Rotate, on bare filenames within the slot directory. Windows will not
	# rename onto an existing file, so the old backup goes first.
	var live_name := live.get_file()
	var backup_name := backup.get_file()
	var temp_name := temp.get_file()

	if dir.file_exists(backup_name):
		dir.remove(backup_name)
	if dir.file_exists(live_name):
		var err := dir.rename(live_name, backup_name)
		if err != OK:
			return _write_failed("cannot rotate save to backup (%s)" % error_string(err))
	var err_final := dir.rename(temp_name, live_name)
	if err_final != OK:
		return _write_failed("cannot promote temp save (%s)" % error_string(err_final))

	last_save_unix = int(payload["saved_unix"])
	last_error = ""
	EventBus.save_written.emit()
	return true


func _write_failed(reason: String) -> bool:
	last_error = reason
	push_error("SaveManager: save failed - %s" % reason)
	EventBus.save_failed.emit(reason)
	return false


# -------------------------------------------------------------------- reading

## Returns true if any save was loaded. A fresh game is not a failure.
func load_game() -> bool:
	last_load_was_backup = false

	var data := _read(save_path())
	if data.is_empty():
		data = _read(backup_path())
		if not data.is_empty():
			last_load_was_backup = true
			push_warning("SaveManager: main save unreadable, recovered from backup")

	if data.is_empty():
		return false

	_apply(data)
	# Emitted before the offline award so Prestige and CampManager have
	# reapplied their bonuses - the idle rate depends on legend_count.
	EventBus.save_loaded.emit(last_load_was_backup)
	_award_offline_progress()
	return true


## Pay out what the helpers earned while the game was closed.
func _award_offline_progress() -> void:
	last_offline_grit = 0.0
	last_offline_capped = false
	last_offline_seconds = seconds_since_save()
	if last_offline_seconds <= 0:
		return

	var rate := GameState.effective_idle_rate()
	if rate <= 0.0:
		# Either no helpers, or no first Legend yet. Still report the time away
		# so a listener can say "nothing was earned" rather than nothing.
		EventBus.offline_earnings.emit(0.0, last_offline_seconds, false)
		return

	var counted := last_offline_seconds
	if counted > OFFLINE_CAP_SECONDS:
		counted = OFFLINE_CAP_SECONDS
		last_offline_capped = true

	last_offline_grit = floorf(float(counted) * rate * OFFLINE_EFFICIENCY)
	if last_offline_grit > 0.0:
		GameState.grit += last_offline_grit
		GameState.lifetime_grit += last_offline_grit
	EventBus.offline_earnings.emit(
		last_offline_grit, last_offline_seconds, last_offline_capped
	)


## What `seconds` away would be worth right now, without awarding it. Used by
## the shop's Helpers blurb and by the tests.
func offline_grit_for(seconds: int) -> float:
	var rate := GameState.effective_idle_rate()
	if rate <= 0.0 or seconds <= 0:
		return 0.0
	return floorf(float(mini(seconds, OFFLINE_CAP_SECONDS)) * rate * OFFLINE_EFFICIENCY)


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("SaveManager: cannot open %s" % path)
		return {}
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveManager: %s is not valid JSON" % path)
		return {}

	var data: Dictionary = parsed
	var version := int(data.get("version", 0))
	if version <= 0 or version > GameState.SAVE_VERSION:
		# A save from a NEWER build. Refuse rather than mangle it.
		push_warning("SaveManager: %s has unsupported version %d" % [path, version])
		return {}
	return data


func _apply(data: Dictionary) -> void:
	var state: Variant = data.get("state", {})
	if typeof(state) == TYPE_DICTIONARY:
		GameState.from_dict(state)
	var upgrades: Variant = data.get("upgrades", {})
	if typeof(upgrades) == TYPE_DICTIONARY:
		UpgradeManager.from_dict(upgrades)
	# Cosmetics before achievements: "own a cosmetic" is an achievement, so
	# the wrong order would award it a load late.
	var cosmetics: Variant = data.get("cosmetics", {})
	if typeof(cosmetics) == TYPE_DICTIONARY:
		Cosmetics.from_dict(cosmetics)
	var achievements: Variant = data.get("achievements", {})
	if typeof(achievements) == TYPE_DICTIONARY:
		Achievements.from_dict(achievements)
	last_save_unix = int(data.get("saved_unix", 0))


## Seconds since the save was written. Stage 4's offline progress (capped at
## 8 hours at 50% efficiency) is computed from this.
func seconds_since_save() -> int:
	if last_save_unix <= 0:
		return 0
	return maxi(0, int(Time.get_unix_time_from_system()) - last_save_unix)


# ------------------------------------------------------------------ utilities

func has_save(for_slot: int = -1) -> bool:
	return FileAccess.file_exists(save_path(for_slot)) \
		or FileAccess.file_exists(backup_path(for_slot))


# ------------------------------------------------------------------- slots

func _ensure_dir() -> void:
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)


## Switch to another slot and load whatever is in it.
##
## Saves the CURRENT slot first. Someone picking a different save from the
## pause menu has not asked to throw away the one they were playing, and the
## 30-second autosave may be 29 seconds away.
func use_slot(index: int, save_current: bool = true) -> void:
	var wanted := clampi(index, 0, SLOT_COUNT - 1)
	if save_current and autosave_enabled and has_save():
		save_game()
	slot = wanted
	_remember_slot()

	GameState.reset_meta()
	UpgradeManager.reset_all()
	Achievements.reset_all()
	Cosmetics.reset_all()
	Prestige.apply_bonuses()
	load_game()


## A one-line summary of a slot, for the chooser, WITHOUT loading it.
##
## Reading the file and pulling four numbers out is far cheaper and far safer
## than loading each slot into the live game to look at it - which would have
## to be undone afterwards, and would fire every signal in the game five times.
func slot_summary(index: int) -> Dictionary:
	var empty := {
		"exists": false, "best_height": 0.0, "grit": 0.0,
		"play_time": 0.0, "legend": 0, "saved_unix": 0, "zone": "",
	}
	var data := _read(save_path(index))
	if data.is_empty():
		data = _read(backup_path(index))
	if data.is_empty():
		return empty

	var state: Variant = data.get("state", {})
	if typeof(state) != TYPE_DICTIONARY:
		return empty
	var s: Dictionary = state
	var best := float(s.get("best_height", 0.0))
	return {
		"exists": true,
		"best_height": best,
		"grit": float(s.get("grit", 0.0)),
		"play_time": float(s.get("total_play_time", 0.0)),
		"legend": int(s.get("legend_points", 0)),
		"saved_unix": int(data.get("saved_unix", 0)),
		"zone": ZoneManager.zone_name(ZoneManager.index_at_height(best)),
	}


## Erase one slot's files without touching the live game, unless it is the
## slot currently being played - in which case the game is reset too, or the
## next autosave would write it straight back.
func erase_slot(index: int) -> void:
	var target := clampi(index, 0, SLOT_COUNT - 1)
	for path: String in [
		save_path(target), backup_path(target), temp_path(target)
	]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	if target == slot:
		GameState.reset_meta()
		UpgradeManager.reset_all()
		Achievements.reset_all()
		Cosmetics.reset_all()
		Prestige.apply_bonuses()
		last_save_unix = 0
		_timer = 0.0


func _remember_slot() -> void:
	var file := FileAccess.open(LAST_SLOT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(str(slot))
		file.close()


func _recall_slot() -> void:
	if not FileAccess.file_exists(LAST_SLOT_PATH):
		return
	var file := FileAccess.open(LAST_SLOT_PATH, FileAccess.READ)
	if file == null:
		return
	slot = clampi(int(file.get_as_text().strip_edges()), 0, SLOT_COUNT - 1)
	file.close()


## Delete every save file and reset progression. Used by "New Game" and by the
## test harness; always confirm with the player before calling it.
func wipe() -> void:
	for path: String in [save_path(), backup_path(), temp_path()]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	GameState.reset_meta()
	UpgradeManager.reset_all()
	Achievements.reset_all()
	Cosmetics.reset_all()
	last_save_unix = 0
	_timer = 0.0


## Absolute path of the save directory, for the settings screen's
## "open save folder" button in Stage 6.
func save_directory() -> String:
	return ProjectSettings.globalize_path("user://")
