extends Node
## Prestige - becoming a Legend. Autoloaded as "Prestige", after UpgradeManager.
##
## You give up the climb and keep the reputation: Grit, every upgrade level,
## your best height, your camps and your milestones all go. What you keep is
## Legend points, which permanently multiply what the mountain pays and how
## hard you can push, plus every boulder you have unlocked.
##
## WHY RESETTING THE CAMPS IS THE RIGHT CALL
##
## Keeping them would make a prestige almost free, and the whole point of the
## loop is that you climb the mountain again, faster, as someone who has done
## it before. The Legend bonus is tuned so the second ascent to where you were
## takes a fraction of the first.
##
## WHY OFFLINE EARNINGS ARE GATED ON THIS
##
## The brief asks for full idle only after the first prestige. Rather than a
## separate flag, GameState.effective_idle_rate() simply returns zero while
## legend_count is zero. Before your first Legend, helpers push with you;
## after it, they also work while you are away.

## Below this you cannot prestige at all. Reaching 500 m takes an hour and a
## half or so of real play, which is where the brief puts the first one.
const MIN_HEIGHT := 500.0

## Points scale with the 0.55 power of height, so each prestige is worth more
## than the last but with firmly diminishing returns - 500 m gives 3, 4000 m
## gives 9, and there is no height that gives fifty.
const POINT_SCALE := 3.0
const POINT_EXPONENT := 0.55

## Each Legend point compounds. 1.08^30 is about ten times, which is a
## meaningful head start without making the early mountain trivial.
const GRIT_PER_POINT := 0.08
const PUSH_PER_POINT := 0.03


func _ready() -> void:
	apply_bonuses()
	EventBus.save_loaded.connect(_on_save_loaded)


func _on_save_loaded(_was_backup: bool) -> void:
	apply_bonuses()


# -------------------------------------------------------------------- queries

## Legend points a prestige at `height` would award.
func points_for_height(height: float) -> int:
	if height < MIN_HEIGHT:
		return 0
	return int(floorf(POINT_SCALE * pow(height / MIN_HEIGHT, POINT_EXPONENT)))


## Points the player would get for prestiging right now.
func points_available() -> int:
	return points_for_height(GameState.best_height)


func can_become_legend() -> bool:
	return points_available() > 0


## Why you cannot prestige yet, for the shop panel. Empty means you can.
func lock_reason() -> String:
	if can_become_legend():
		return ""
	return "Reach %s  (you are at %s)" % [
		Num.format_height(MIN_HEIGHT), Num.format_height(GameState.best_height)
	]


## Metres still to climb before a prestige is possible, or 0.0 if it already is.
func metres_to_legend() -> float:
	return maxf(0.0, MIN_HEIGHT - GameState.best_height)


# -------------------------------------------------------------------- bonuses

func grit_mult_for_points(points: int) -> float:
	return pow(1.0 + GRIT_PER_POINT, float(maxi(points, 0)))


func push_mult_for_points(points: int) -> float:
	return pow(1.0 + PUSH_PER_POINT, float(maxi(points, 0)))


## Write the Legend bonuses into GameState. These live outside the upgrade
## stat block, so a purchase cannot wipe them - but they do have to be
## reapplied after a load, which _on_save_loaded handles.
func apply_bonuses() -> void:
	GameState.legend_grit_mult = grit_mult_for_points(GameState.legend_points)
	GameState.legend_push_mult = push_mult_for_points(GameState.legend_points)


## One-line summary for the shop panel.
func describe_bonuses() -> String:
	return "%d Legend  -  Grit x%.2f, push x%.2f" % [
		GameState.legend_points,
		GameState.legend_grit_mult,
		GameState.legend_push_mult,
	]


# ------------------------------------------------------------------- the act

## Do it. Returns the points earned, or 0 if the player did not qualify.
func become_legend() -> int:
	var earned := points_available()
	if earned <= 0:
		return 0

	GameState.legend_points += earned
	GameState.legend_count += 1

	# Order matters: reset the climb first, then reapply the bonuses, or
	# UpgradeManager's rebuild would run against the old multipliers.
	GameState.reset_climb()
	UpgradeManager.reset_all()
	apply_bonuses()
	# Height gates are now unmet, but an unlocked boulder stays unlocked - and
	# this is also where a Legend-gated one (Crystal, Meteorite) arrives.
	BoulderCatalog.refresh_unlocks()
	BoulderCatalog.apply_modifiers()

	EventBus.became_legend.emit(GameState.legend_count, earned)
	EventBus.screen_flash_requested.emit(Color(1.0, 0.94, 0.72, 0.5), 0.9)
	return earned
