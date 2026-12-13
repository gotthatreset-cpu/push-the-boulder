extends Node
## EventBus - a global signal hub so systems never need direct references
## to each other. Autoloaded as "EventBus".
##
## Rule of thumb used throughout this project: anything that more than one
## system cares about is announced here. Anything private to one system stays
## a local signal on that node.

# --- Run lifecycle ---
signal run_started
signal run_ended(peak_height: float, grit_earned: float)

# --- Climb state (fired often; keep listeners cheap) ---
signal height_changed(height: float)
signal stamina_changed(current: float, maximum: float)
signal push_state_changed(pushing: bool)

# --- Boulder events ---
signal boulder_slipped(severity: float)
signal boulder_impact(speed: float, world_position: Vector2)
signal boulder_rolled_back

# --- Economy / feedback ---
signal grit_awarded(amount: float, world_position: Vector2)
signal milestone_reached(height: float)

# --- Upgrades (Stage 2) ---
signal upgrade_purchased(id: String, new_level: int)
## Endurance's Second Wind caught a collapse. Stage 5 counts these.
signal second_wind_triggered
## Fired whenever the stat block is rebuilt, by a purchase, a load, or a
## prestige. Anything that caches a stat should listen and re-read.
signal stats_recomputed

# --- Achievements, cosmetics and events (Stage 5) ---
signal achievement_unlocked(id: String, display_name: String, description: String)
signal stardust_awarded(amount: int, world_position: Vector2)
signal cache_found(stardust: int, world_position: Vector2)
signal cosmetic_equipped(slot: String, id: String)
signal random_event_started(id: String, display_name: String, description: String)
signal random_event_ended(id: String)
## The top of the mountain, once per ascent.
signal summit_reached(altitude: float)

# --- Prestige, camps and boulders (Stage 4) ---
signal became_legend(legend_count: int, points_earned: int)
signal camp_unlocked(index: int, camp_name: String)
signal camp_selected(index: int)
signal boulder_unlocked(id: String, display_name: String)
## Grit earned by helpers while the game was closed.
signal offline_earnings(grit: float, seconds_away: int, capped: bool)

# --- Persistence (Stage 2) ---
signal save_written
signal save_loaded(was_backup: bool)
signal save_failed(reason: String)

# --- Presentation requests ---
signal camera_shake_requested(trauma: float)
signal screen_flash_requested(colour: Color, duration: float)

# --- Zones and hazards (Stage 3) ---
signal zone_changed(index: int, zone_name: String)
signal hazard_triggered(hazard_name: String, world_position: Vector2)

# --- Hero powers ---
signal power_unlocked(id: String)
## The button was pressed: the cutscene is starting.
signal power_used(id: String)
## The cutscene is over and the boulder is on its way.
signal power_struck(id: String, world_position: Vector2)
## It has recharged.
signal power_ready(id: String)
