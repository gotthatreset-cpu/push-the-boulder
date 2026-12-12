class_name StatInfo
extends RefCounted
## Presentation metadata for the stat block - names, units, and which
## direction counts as an improvement.
##
## This is deliberately separate from UpgradeManager: that file decides what
## the numbers ARE, this one decides how a player reads them. The shop, the
## stats screen (Stage 5) and the debug overlay (Stage 6) all go through here
## so a stat is never described two different ways in two different places.

## MULT     - a multiplier around 1.0, shown as a percentage of baseline.
## FRACTION - a 0..1 chance or proportion, shown as percentage points.
## METRES   - a distance.
## SPEED    - metres per second.
## POINTS   - a raw quantity (stamina, newtons of helper push).
## RATE     - a per-second quantity (Grit earned while away).
enum Kind { MULT, FRACTION, METRES, SPEED, POINTS, RATE }

const INFO: Dictionary = {
	"push_force_mult":
		{ "label": "Push force", "kind": Kind.MULT, "higher_better": true },
	"slip_danger_mult":
		{ "label": "Slips begin at", "kind": Kind.MULT, "higher_better": false },
	"push_height_bias":
		{ "label": "Topspin", "kind": Kind.FRACTION, "higher_better": true },
	"stamina_max":
		{ "label": "Stamina", "kind": Kind.POINTS, "higher_better": true },
	"stamina_drain_mult":
		{ "label": "Stamina cost", "kind": Kind.MULT, "higher_better": false },
	"stamina_regen_mult":
		{ "label": "Recovery rate", "kind": Kind.MULT, "higher_better": true },
	"regain_grip_at":
		{ "label": "Regrip point", "kind": Kind.FRACTION, "higher_better": false },
	"second_wind_chance":
		{ "label": "Second wind", "kind": Kind.FRACTION, "higher_better": true },
	"slip_resistance":
		{ "label": "Slip resistance", "kind": Kind.FRACTION, "higher_better": true },
	"slip_severity_mult":
		{ "label": "Slip severity", "kind": Kind.MULT, "higher_better": false },
	"rollback_limit":
		{ "label": "Slip tolerance", "kind": Kind.METRES, "higher_better": true },
	"reach":
		{ "label": "Reach", "kind": Kind.METRES, "higher_better": true },
	"push_walk_speed":
		{ "label": "Climb speed", "kind": Kind.SPEED, "higher_better": true },
	"walk_speed":
		{ "label": "Walk speed", "kind": Kind.SPEED, "higher_better": true },
	"grit_mult":
		{ "label": "Grit earned", "kind": Kind.MULT, "higher_better": true },
	"milestone_grit_mult":
		{ "label": "Milestone bonus", "kind": Kind.MULT, "higher_better": true },
	"helper_push_force":
		{ "label": "Helper push", "kind": Kind.POINTS, "higher_better": true },
	"idle_grit_rate":
		{ "label": "Grit while away", "kind": Kind.RATE, "higher_better": true },
}


static func label(stat: String) -> String:
	var info: Dictionary = INFO.get(stat, {})
	return String(info.get("label", stat))


## Returns a Kind. Typed as int rather than Kind because the value comes out
## of an untyped Dictionary and GDScript will not implicitly narrow a Variant
## to a named enum.
static func kind(stat: String) -> int:
	var info: Dictionary = INFO.get(stat, {})
	return int(info.get("kind", Kind.POINTS))


static func higher_is_better(stat: String) -> bool:
	var info: Dictionary = INFO.get(stat, {})
	return bool(info.get("higher_better", true))


## True when moving from `was` to `now` is good news for the player. Needed
## because several stats improve by going DOWN (stamina cost, slip severity).
static func is_improvement(stat: String, was: float, now: float) -> bool:
	if higher_is_better(stat):
		return now > was
	return now < was


## The absolute value of a stat, formatted for display: "1.45x", "4.5%",
## "+0.35 m", "1.56 m/s", "124".
static func format_value(stat: String, value: float) -> String:
	match kind(stat):
		Kind.MULT:
			return "%.2fx" % value
		Kind.FRACTION:
			return "%.1f%%" % (value * 100.0)
		Kind.METRES:
			return "%.2f m" % value
		Kind.SPEED:
			return "%.2f m/s" % value
		Kind.RATE:
			return Num.format_rate(value)
		_:
			return "%d" % roundi(value)


## A change in a stat, signed and in the units a player cares about.
## Multipliers read as a percentage of the current value so "+5%" means what
## it sounds like, even once the multiplier has grown well past 1.0.
static func describe_delta(stat: String, was: float, now: float) -> String:
	var delta := now - was
	var sign_ := "+" if delta >= 0.0 else "-"
	var mag := absf(delta)
	match kind(stat):
		Kind.MULT:
			if was <= 0.0:
				return "%s%.2fx" % [sign_, mag]
			return "%s%.1f%%" % [sign_, mag / was * 100.0]
		Kind.FRACTION:
			return "%s%.1f%%" % [sign_, mag * 100.0]
		Kind.METRES:
			return "%s%.2f m" % [sign_, mag]
		Kind.SPEED:
			return "%s%.2f m/s" % [sign_, mag]
		Kind.RATE:
			return "%s%s" % [sign_, Num.format_rate(mag)]
		_:
			return "%s%s" % [sign_, Num.format(mag)]
