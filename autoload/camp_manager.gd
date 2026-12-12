extends Node
## CampManager - the checkpoint camps, one at the foot of each zone.
## Autoloaded as "CampManager", after ZoneManager.
##
## A camp unlocks the first time you reach its zone, and a run can begin at any
## camp you have unlocked. This is what makes the upper mountain reachable at
## all: an un-upgraded run covers about three metres, and Space Ascent starts
## at 2800.
##
## Camps are DERIVED FROM THE ZONES rather than listed separately. Camp i sits
## at zone i's start_height, so adding a ninth zone to zones.json adds a ninth
## camp with no further work, and the two can never disagree about where a
## boundary is.
##
## Camp 0 is the bottom of the mountain. It is always unlocked, and it is the
## only camp a fresh save or a fresh Legend has.

## A camp sits this far ABOVE its zone boundary rather than exactly on it.
##
## Exactly on the boundary is a coin flip. distance_at_height() interpolates
## between two cached frames, and frame_at_distance() interpolates back, so the
## altitude a run actually starts at lands a few centimetres either side of the
## number asked for. Half the time that is below the boundary - and then you
## resume at "Glacier Camp" and the HUD tells you you are in the Snowline.
##
## Half a metre is invisible to the player and unambiguous to the zone lookup.
const BOUNDARY_LIFT := 0.5

signal camps_changed


func _ready() -> void:
	EventBus.height_changed.connect(_on_height_changed)
	EventBus.save_loaded.connect(_on_save_loaded)
	refresh_unlocks()


func _on_save_loaded(_was_backup: bool) -> void:
	refresh_unlocks()


# ------------------------------------------------------------------- queries

func count() -> int:
	return ZoneManager.zone_count()


## Altitude of camp `index`.
func altitude_of(index: int) -> float:
	return float(ZoneManager.zone(index).get("start_height", 0.0))


## Camps are named after their zone: "Meadow Camp", "Glacier Camp".
func name_of(index: int) -> String:
	if index == 0:
		return "The Bottom"
	return "%s Camp" % ZoneManager.zone_name(index)


func is_unlocked(index: int) -> bool:
	return index >= 0 and index < GameState.camps_unlocked


func unlocked_count() -> int:
	return clampi(GameState.camps_unlocked, 1, count())


## The highest camp available, which is where a player almost always wants to
## start. Used as the default selection.
func highest_unlocked() -> int:
	return unlocked_count() - 1


func selected() -> int:
	return clampi(GameState.camp_selected, 0, highest_unlocked())


func selected_altitude() -> float:
	return altitude_of(selected())


## Why camp `index` is not available, for the shop panel.
func lock_reason(index: int) -> String:
	if is_unlocked(index):
		return ""
	return "Reach %s" % Num.format_height(altitude_of(index))


# ----------------------------------------------------------------- unlocking

func _on_height_changed(_run_height: float) -> void:
	refresh_unlocks()
	_step_back_up()


## Unlock every camp at or below the best height ever reached. Driven from
## best_height rather than the current altitude so a camp cannot be lost by
## rolling back down past it.
func refresh_unlocks() -> void:
	var target := 1
	for i: int in count():
		if GameState.best_height >= altitude_of(i):
			target = i + 1
	target = clampi(target, 1, count())
	if target <= GameState.camps_unlocked:
		return

	# Newly unlocked. Announce each one; players should know a camp appeared.
	for i: int in range(GameState.camps_unlocked, target):
		EventBus.camp_unlocked.emit(i, name_of(i))
	GameState.camps_unlocked = target
	# Opening a new camp moves you to it. Having to go and select the camp you
	# just earned would be busywork, and nobody wants to restart the climb
	# from the bottom by accident.
	GameState.camp_selected = highest_unlocked()
	camps_changed.emit()


# ------------------------------------------------------------ too high to start

## He was moved down by step_down() and should be moved back as he climbs.
var _stepped_down: bool = false


## He could not get going from this camp, so start from the one below.
##
## Reaching a camp normally proves he can climb from it. A heavier boulder, a
## helping wind, or a save from before the air got thin can all put him
## somewhere he cannot, and there he would try for ever and earn nothing.
## Returns the name of the new camp, or "" at the bottom.
func step_down() -> String:
	if selected() <= 0:
		return ""
	GameState.camp_selected = selected() - 1
	_stepped_down = true
	camps_changed.emit()
	return name_of(selected())


## Past the next camp up again: start from there next time.
func _step_back_up() -> void:
	if not _stepped_down or not GameState.run_active:
		return
	if selected() >= highest_unlocked():
		_stepped_down = false
	elif GameState.altitude() > altitude_of(selected() + 1) + 5.0:
		GameState.camp_selected = selected() + 1
		camps_changed.emit()


# ----------------------------------------------------------------- selection

## Start future runs from camp `index`. Returns false if it is locked.
func select(index: int) -> bool:
	if not is_unlocked(index):
		return false
	GameState.camp_selected = index
	_stepped_down = false  # the player's own choice stands
	EventBus.camp_selected.emit(index)
	camps_changed.emit()
	return true


## Distance along the path where the selected camp sits, for RunController.
## Takes the mountain rather than finding it, so this file stays testable
## without a scene.
func selected_distance(slope: Slope, minimum: float) -> float:
	if slope == null:
		return minimum
	var altitude := selected_altitude()
	if altitude <= 0.0:
		return minimum
	return maxf(minimum, slope.distance_at_height(altitude + BOUNDARY_LIFT))
