class_name StatInfo
extends RefCounted
## Presentation metadata for the stat block - names, units, and which
## direction counts as an improvement.
##
## This is deliberately separate from UpgradeManager: that file decides what
## the numbers ARE, this one decides how a player reads them. The shop, the
## stats screen (Stage 5) and the debug overlay (Stage 6) all go through here
## so a stat is never described two different ways in two different places.
##
## What the player reads comes from gain(): what a change gives, always worded
## as good news, what that means on the hill, and the number before and after.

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
	"brace_fraction":
		{ "label": "Hold when it rolls back", "kind": Kind.FRACTION, "higher_better": true },
	"stamina_max":
		{ "label": "Stamina", "kind": Kind.POINTS, "higher_better": true },
	"stamina_drain_mult":
		{ "label": "Stamina cost", "kind": Kind.MULT, "higher_better": false },
	"known_ground_drain_mult":
		{ "label": "Stamina cost on known ground", "kind": Kind.MULT, "higher_better": false },
	"low_stamina_drain_mult":
		{ "label": "Stamina cost below half", "kind": Kind.MULT, "higher_better": false },
	"second_wind_chance":
		{ "label": "Second wind", "kind": Kind.FRACTION, "higher_better": true },
	"slip_resistance":
		{ "label": "Slip resistance", "kind": Kind.FRACTION, "higher_better": true },
	"slip_severity_mult":
		{ "label": "Slip severity", "kind": Kind.MULT, "higher_better": false },
	"rollback_limit":
		{ "label": "Slip tolerance", "kind": Kind.METRES, "higher_better": true },
	"reach":
		{ "label": "Reach", "kind": Kind.MULT, "higher_better": true },
	"push_walk_speed":
		{ "label": "Climb speed", "kind": Kind.SPEED, "higher_better": true },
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


# ------------------------------------------------------------- in plain words

## One change to one stat, said so that nobody has to know what the stat is.
##
##   gives   "Pushes 5% harder"                        the headline
##   short   "+5% push"                                for the bottom bar
##   means   "Gets the boulder up steeper ground."     what it does in play
##   before, after   "100%", "105%"                    the same thing, measured
##   measure "Push strength"                           what those two are of
##
## Percentages compare with what he has NOW, because that is the difference
## buying it will make. `own_push` is his own push in newtons, which helpers are
## measured against: nobody knows what 85 N is.
static func gain(
	stat: String, was: float, now: float, own_push: float = 4300.0
) -> Dictionary:
	var more := _percent(now / was - 1.0) if was > 0.0 else ""
	var less := _percent(1.0 - now / was) if was > 0.0 else ""
	match stat:
		"push_force_mult":
			return _say(
				"Pushes %s harder" % more, "+%s push" % more,
				"Gets the boulder up steeper, higher ground.",
				"Push strength", _share(was), _share(now))
		"slip_danger_mult":
			var danger := _auto(&"slip_danger_ratio")
			return _say(
				"Hands hold until the bar is down to %s" % _percent(danger * now),
				"grip to %s of bar" % _percent(danger * now),
				"Below that his hands start to slip.",
				"Slips begin at", _percent(danger * was), _percent(danger * now))
		"brace_fraction":
			var kept := _percent(1.0 - (1.0 - now) / maxf(1.0 - was, 0.001))
			var first := 1.0 - Boulder2D.BRACE_FRACTION
			return _say(
				"Boulder rolls back %s less" % kept,
				"%s less roll-back" % kept,
				"When it starts to slide down on him, he stops it sooner.",
				"Roll-back",
				_share((1.0 - was) / first), _share((1.0 - now) / first))
		"stamina_max":
			return _say(
				"+%s stamina" % _number(now - was), "+%s stamina" % _number(now - was),
				"A bigger bar: every climb lasts longer.",
				"Full bar", "%d" % roundi(was), "%d" % roundi(now))
		"stamina_drain_mult":
			var lasts := _percent(was / now - 1.0)
			return _say(
				"Stamina lasts %s longer" % lasts, "%s less tiring" % _percent(1.0 - now / was),
				"Pushing empties the bar more slowly.",
				"Stamina used", _share(was), _share(now))
		"known_ground_drain_mult":
			var easier := _percent(1.0 - now / was)
			return _say(
				"Known ground tires him %s less" % easier,
				"%s easier old ground" % easier,
				"Ground below his record. More of the bar is left for new height.",
				"Stamina used there", _share(was), _share(now))
		"low_stamina_drain_mult":
			var stretch := _percent(was / now - 1.0)
			return _say(
				"The last half of the bar lasts %s longer" % stretch,
				"low bar lasts +%s" % stretch,
				"More height before it runs empty and the climb is over.",
				"Stamina used below half", _share(was), _share(now))
		"second_wind_chance":
			return _say(
				"+%s chance to be saved" % _percent(now - was),
				"+%s to be saved" % _percent(now - was),
				"An empty bar may fill up again instead of losing the boulder. "
					+ "Once per climb.",
				"Chance", _share(was), _share(now))
		"slip_resistance":
			var fewer := _percent(1.0 - (1.0 - now) / maxf(1.0 - was, 0.001))
			return _say(
				"Hands slip %s less often" % fewer, "%s fewer slips" % fewer,
				"Hands slip when the bar is nearly empty, worst on ice.",
				"Slips", _share(1.0 - was), _share(1.0 - now))
		"slip_severity_mult":
			return _say(
				"Slips push him back %s less" % less, "%s softer slips" % less,
				"When his hands do slip, the boulder gets away more gently.",
				"Force of a slip", _share(was), _share(now))
		"rollback_limit":
			return _say(
				"Can roll back %s further" % _metres(now - was),
				"+%s to catch it" % _metres(now - was),
				"More room to catch the boulder before it is lost.",
				"Lost after rolling back", _metres(was), _metres(now))
		"reach":
			return _say(
				"+%s top speed" % more, "+%s top speed" % more,
				"Longer arms stay on the boulder when it rolls faster.",
				"Reach", _share(was / _base_reach()), _share(now / _base_reach()))
		"push_walk_speed":
			return _say(
				"Walks %s faster" % more, "+%s walk speed" % more,
				"Climbs new ground faster, if he is strong enough for it.",
				"Walking speed", "%.2f m/s" % was, "%.2f m/s" % now)
		"grit_mult":
			return _say(
				"Earns %s more Grit" % more, "+%s Grit" % more,
				"Every metre he climbs pays more.",
				"Grit earned", _share(was), _share(now))
		"milestone_grit_mult":
			return _say(
				"Milestones pay %s more" % more, "+%s milestone Grit" % more,
				"The bonus for reaching 10 m, 25 m, 50 m and so on for the first time.",
				"Milestone bonus", _share(was), _share(now))
		"helper_push_force":
			return _say(
				"+%s extra push" % _percent((now - was) / own_push),
				"+%s extra push" % _percent((now - was) / own_push),
				"Helpers never tire. More push gets past steeper, higher ground.",
				"Added to his own push",
				_share(was / own_push), _share(now / own_push))
		"idle_grit_rate":
			return _say(
				"+%s Grit/s while you are away" % _number(now - was),
				"+%s Grit/s away" % _number(now - was),
				"Away pay starts with your first Legend.",
				"Away pay", "%s/s" % _number(was), "%s/s" % _number(now))
	return _say(
		"%s %s" % [label(stat), describe_delta(stat, was, now)],
		describe_delta(stat, was, now), "", label(stat),
		format_value(stat, was), format_value(stat, now))


static func _say(
	gives: String, short: String, means: String,
	measure: String, before: String, after: String
) -> Dictionary:
	return {
		"gives": gives, "short": short, "means": means,
		"measure": measure, "before": before, "after": after,
	}


## "5%", "4.3%", "120%": one decimal only where it says something.
static func _percent(ratio: float) -> String:
	return _number(ratio * 100.0) + "%"


## A share of where he started: "115%", and "12x" once that stops being readable.
static func _share(ratio: float) -> String:
	if ratio >= 10.0:
		return "%.1fx" % ratio
	if ratio >= 2.0:
		return "%d%%" % roundi(ratio * 100.0)
	return _percent(ratio)


static func _number(value: float) -> String:
	if absf(value) >= 9999.5:
		return Num.format(value, 1)
	if absf(value) >= 999.5 or is_equal_approx(value, roundf(value)):
		return "%d" % roundi(value)
	return ("%.1f" % value).trim_suffix(".0")


static func _metres(value: float) -> String:
	return ("%.2f" % value).trim_suffix("0").trim_suffix(".0") + " m"


static var _pusher_defaults: Dictionary = {}


## The climber's own settings, read off him so these words cannot drift from
## what he does.
static func _auto(setting: StringName) -> float:
	if _pusher_defaults.is_empty():
		var pusher := Pusher.new()
		for key: StringName in [
			&"slip_danger_ratio", &"base_push_force",
		]:
			_pusher_defaults[key] = float(pusher.get(key))
		pusher.free()
	return float(_pusher_defaults[setting])


## His own push in newtons, for a given strength.
static func own_push(strength: float) -> float:
	return _auto(&"base_push_force") * strength


static func _base_reach() -> float:
	return 1.15
