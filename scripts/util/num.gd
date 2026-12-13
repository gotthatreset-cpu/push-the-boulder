class_name Num
extends RefCounted
## Number formatting for an incremental game, where values span 1 to 1e30+.
##
## format(1234)        -> "1.23K"
## format(1234, 0)     -> "1K"
## format(999)         -> "999"
## format(4.2e9)       -> "4.20B"
## format_height(12.4) -> "12.4 m"

const SUFFIXES: Array[String] = [
	"", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc",
]


## Compact suffix notation. Values under 1000 print whole; above that they
## carry `decimals` places so the number still moves visibly as it climbs.
static func format(value: float, decimals: int = 2) -> String:
	if is_nan(value):
		return "0"
	var sign_text := "-" if value < 0.0 else ""
	var v := absf(value)

	if v < 1000.0:
		# Whole numbers below 1K - "847" reads better than "847.00".
		return sign_text + str(int(v))

	var tier := 0
	while v >= 1000.0 and tier < SUFFIXES.size() - 1:
		v /= 1000.0
		tier += 1

	# Past the named suffixes, fall back to scientific notation.
	if v >= 1000.0:
		return sign_text + ("%.2e" % (v * pow(1000.0, tier)))

	return sign_text + ("%.*f" % [decimals, v]) + SUFFIXES[tier]


## Heights stay in metres with one decimal until they get large, then switch
## to kilometres - the summit is a long way up.
static func format_height(metres: float) -> String:
	if absf(metres) < 1000.0:
		return "%.1f m" % metres
	return "%.2f km" % (metres / 1000.0)


## A height somebody chose rather than one he has got to: "350 m", "1,200 m".
static func format_mark(metres: float) -> String:
	var whole := roundi(metres)
	if whole < 1000:
		return "%d m" % whole
	return "%d,%03d m" % [whole / 1000, whole % 1000]


## "2m 14s" / "1h 03m" / "12s" - used by the stats screen and debug overlay.
static func format_duration(seconds: float) -> String:
	var s := int(maxf(seconds, 0.0))
	if s < 60:
		return "%ds" % s
	if s < 3600:
		return "%dm %02ds" % [s / 60, s % 60]
	return "%dh %02dm" % [s / 3600, (s % 3600) / 60]


## A rate, e.g. "12.4K/s".
## Rates span a far wider range than other numbers and the small end matters:
## one Mountain Goat earns 0.02 Grit/s, and format() rounds anything under 1 to
## "0". So small rates keep their decimals instead of reading as nothing.
static func format_rate(per_second: float) -> String:
	var v := absf(per_second)
	if v > 0.0 and v < 10.0:
		return ("-" if per_second < 0.0 else "") + ("%.2f" % v) + "/s"
	return format(per_second) + "/s"


## Percentage with sensible precision: "0.4%", "12%", "250%".
static func format_percent(ratio: float) -> String:
	var pct := ratio * 100.0
	if absf(pct) < 10.0:
		return "%.1f%%" % pct
	return "%d%%" % int(round(pct))
