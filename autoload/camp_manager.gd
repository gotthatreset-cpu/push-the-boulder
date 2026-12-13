extends Node
## CampManager - the checkpoint camps, one at the foot of each zone.
## Autoloaded as "CampManager", after ZoneManager.
##
## A camp unlocks the first time you reach its zone, and a run can begin at any
## camp you have unlocked - if you ask for it, in the shop. A climb that fails
## puts you back at the bottom.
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


## The highest camp available.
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
	return "Reach %s" % Num.format_mark(altitude_of(index))


# ----------------------------------------------------------------- unlocking

func _on_height_changed(_run_height: float) -> void:
	refresh_unlocks()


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
	# Opening a camp does NOT move you to it. A lost boulder goes back to the
	# bottom; starting higher up is something to choose, in the shop.
	camps_changed.emit()


# ------------------------------------------------------------- after a failure

## He could not push it any further, or it got away: the next climb starts at
## the bottom, whichever camp this one began from.
func back_to_the_bottom() -> void:
	if GameState.camp_selected == 0:
		return
	GameState.camp_selected = 0
	camps_changed.emit()


# ----------------------------------------------------------------- selection

## Start from camp `index`, until the boulder is lost. Returns false if it is locked.
func select(index: int) -> bool:
	if not is_unlocked(index):
		return false
	GameState.camp_selected = index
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
