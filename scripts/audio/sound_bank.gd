class_name SoundBank
extends RefCounted
## A synthesised stand-in for every basic sound, made in code at boot.
##
## The game plays recordings now (assets/audio, see CREDITS.md there), and
## AudioManager.stream_for() comes here only for one that is missing. These are
## plainly placeholders - filtered noise for footsteps, slow drones for music -
## but they are real audio, so a lost or half-replaced file costs the quality of
## a sound and not the sound.
##
## TECHNICAL NOTES
##
## 16-bit mono PCM in an AudioStreamWAV, because that is the only stream type
## Godot will take a raw buffer for without an import step. Looping sounds are
## crossfaded tail-into-head so the seam is inaudible - a hard loop point in
## noise clicks, and wind that clicks once a second is worse than no wind.

const MIX_RATE := 22050

## Crossfade length for looping sounds, as a fraction of total length.
const LOOP_BLEND := 0.25

static var _cache: Dictionary = {}


## Fetch a sound by name, synthesising it the first time. The names are the
## contract between this file and AudioManager.
static func get_sound(id: String) -> AudioStreamWAV:
	if _cache.has(id):
		return _cache[id]

	var stream: AudioStreamWAV
	match id:
		"wind_light":
			stream = _wind(3.0, 0.35, 900.0)
		"wind_heavy":
			stream = _wind(3.0, 1.0, 1800.0)
		"rumble":
			stream = _rumble(2.5)
		"step_dirt":
			stream = _footstep(0.18, 1400.0, 0.9)
		"step_grass":
			stream = _footstep(0.16, 2600.0, 0.55)
		"step_rock":
			stream = _footstep(0.13, 3200.0, 1.0)
		"step_snow":
			stream = _footstep(0.22, 900.0, 0.4)
		"step_ice":
			stream = _footstep(0.12, 5200.0, 0.75)
		"step_mud":
			stream = _footstep(0.26, 600.0, 0.6)
		"breath_in":
			stream = _breath(0.75, true)
		"breath_out":
			stream = _breath(0.85, false)
		"grunt_light":
			stream = _grunt(0.34, 128.0)
		"grunt_hard":
			stream = _grunt(0.48, 96.0)
		"impact_soft":
			stream = _impact(0.35, 420.0)
		"impact_hard":
			stream = _impact(0.6, 180.0)
		"slip":
			stream = _slip(0.5)
		"thunder":
			stream = _thunder(2.2)
		"chime_good":
			stream = _chime([523.25, 659.25, 783.99], 0.9)
		"chime_great":
			stream = _chime([523.25, 783.99, 1046.5, 1318.5], 1.6)
		"chime_cache":
			stream = _chime([1174.7, 1567.98], 0.7)
		"power_charge":
			stream = _power(1.15, 70.0, 420.0, 0.25, true)
		"power_whoosh":
			stream = _power(0.55, 620.0, 120.0, 0.85, false)
		"power_boom":
			stream = _power(1.30, 110.0, 28.0, 0.50, false)
		"power_beam":
			stream = _power(1.00, 520.0, 300.0, 0.18, false)
		"power_web":
			stream = _power(0.32, 1500.0, 260.0, 0.60, false)
		"ui_click":
			stream = _click(0.06, 1800.0)
		"ui_hover":
			stream = _click(0.04, 2600.0)
		"purchase":
			stream = _chime([392.0, 523.25], 0.4)
		_:
			# Music beds: "music_<mood>".
			if id.begins_with("music_"):
				stream = _drone(id.substr(6))
			else:
				push_warning("SoundBank: unknown sound '%s'" % id)
				stream = _silence(0.1)

	_cache[id] = stream
	return stream


## Every sound this bank can produce. Used by validate.gd so a typo in
## AudioManager's table cannot ship as a silent sound.
static func known_ids() -> Array[String]:
	return [
		"wind_light", "wind_heavy", "rumble",
		"step_dirt", "step_grass", "step_rock", "step_snow", "step_ice",
		"step_mud",
		"breath_in", "breath_out", "grunt_light", "grunt_hard",
		"impact_soft", "impact_hard", "slip", "thunder",
		"chime_good", "chime_great", "chime_cache",
		"ui_click", "ui_hover", "purchase",
	]


## Sounds that are MEANT to be made here: nobody has recorded a superhero.
static func made_ids() -> Array[String]:
	return [
		"power_charge", "power_whoosh", "power_boom", "power_beam", "power_web",
	]


static func clear_cache() -> void:
	_cache.clear()


## The sounds of hero powers, which no recording library has a good one of. A
## buzzing tone that slides from one pitch to another, with a share of noise
## through a filter that follows it. `swells` builds up to the end; otherwise it
## hits at once and dies away.
static func _power(
	seconds: float, from_hz: float, to_hz: float, noisy: float, swells: bool
) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(from_hz * 13.0 + to_hz)
	var phase := 0.0
	var low := 0.0
	for i: int in frames:
		var t := float(i) / float(frames)
		var hz := from_hz * pow(to_hz / from_hz, t)
		phase += hz / float(MIX_RATE)
		# A few harmonics, so it has a body on a phone's small speaker.
		var tone := sin(phase * TAU) + 0.45 * sin(phase * TAU * 2.0 + 0.4) \
			+ 0.25 * sin(phase * TAU * 3.02)
		low += _lowpass_alpha(clampf(hz * 6.0, 300.0, 8000.0)) \
			* (rng.randf_range(-1.0, 1.0) - low)
		var loud := t * t * (1.0 - smoothstep(0.94, 1.0, t)) if swells \
			else minf(t * 60.0, 1.0) * exp(-t * 4.2) * (1.0 - smoothstep(0.90, 1.0, t))
		samples[i] = tanh(
			(tone * (1.0 - noisy) * 0.9 + low * noisy * 3.2) * loud) * 0.85
	return _finish(samples, false)


# --- the synthesisers ------------------------------------------------------

## Wind: noise through a resonant-ish lowpass, with a slow amplitude wander so
## it breathes instead of hissing.
static func _wind(seconds: float, intensity: float, cutoff: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	# Fixed seed: wind is a long loop and it should sound the same every run.
	rng.seed = 571104
	var low := 0.0
	var low2 := 0.0
	var alpha := _lowpass_alpha(cutoff)

	for i: int in frames:
		var t := float(i) / float(MIX_RATE)
		# Two slow sines at incommensurable rates: gusty, never periodic.
		var envelope := 0.55 + 0.3 * sin(t * 0.9) + 0.15 * sin(t * 2.3 + 1.1)
		var noise := rng.randf_range(-1.0, 1.0)
		low += alpha * (noise - low)
		low2 += alpha * (low - low2)  # second pole: softer, less hiss
		samples[i] = low2 * envelope * intensity * 2.2

	return _finish(samples, true)


## The boulder: very low noise plus a sub-bass sine, so it is felt as much as
## heard. AudioManager pitch-shifts this with the rock's speed.
static func _rumble(seconds: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.seed = 74566
	var low := 0.0
	var alpha := _lowpass_alpha(140.0)

	for i: int in frames:
		var t := float(i) / float(MIX_RATE)
		var noise := rng.randf_range(-1.0, 1.0)
		low += alpha * (noise - low)
		var sub := sin(TAU * 42.0 * t) * 0.35 + sin(TAU * 63.0 * t) * 0.18
		var grind := sin(TAU * 110.0 * t + sin(t * 7.0) * 2.0) * 0.12
		samples[i] = (low * 3.2 + sub + grind) * 0.7

	return _finish(samples, true)


## A footstep: a noise burst with a fast attack and a short decay. Brightness
## and body are what make dirt sound unlike ice.
static func _footstep(
	seconds: float, cutoff: float, body: float
) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()  # a footstep that is identical every time reads as a bug
	var low := 0.0
	var alpha := _lowpass_alpha(cutoff)

	for i: int in frames:
		var p := float(i) / float(frames)
		# Near-instant attack, exponential decay.
		var envelope := exp(-p * 14.0) * minf(p * 60.0, 1.0)
		var noise := rng.randf_range(-1.0, 1.0)
		low += alpha * (noise - low)
		var thud := sin(TAU * 70.0 * float(i) / float(MIX_RATE)) * body * 0.5
		samples[i] = (low * 1.8 + thud * exp(-p * 24.0)) * envelope

	return _finish(samples, false)


## Breathing: filtered noise swelling and falling. Inhale rises, exhale falls.
static func _breath(seconds: float, inhale: bool) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var low := 0.0

	for i: int in frames:
		var p := float(i) / float(frames)
		# A sine window, so it fades in and out rather than clicking.
		var envelope := sin(p * PI)
		# Sweeping the cutoff is what makes it read as breath and not static.
		var cutoff := lerpf(700.0, 1900.0, p if inhale else 1.0 - p)
		var alpha := _lowpass_alpha(cutoff)
		var noise := rng.randf_range(-1.0, 1.0)
		low += alpha * (noise - low)
		samples[i] = low * envelope * 1.6

	return _finish(samples, false)


## A grunt: a low tone with noise on top and a vocal-ish falling pitch.
static func _grunt(seconds: float, root: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var low := 0.0
	var alpha := _lowpass_alpha(2200.0)
	var phase := 0.0

	for i: int in frames:
		var p := float(i) / float(frames)
		var envelope := minf(p * 12.0, 1.0) * exp(-p * 3.4)
		# Pitch falls through the grunt - effort, then release.
		var hz := root * lerpf(1.12, 0.82, p)
		phase += TAU * hz / float(MIX_RATE)
		var tone := sin(phase) * 0.6 + sin(phase * 2.0) * 0.22 \
			+ sin(phase * 3.0) * 0.1
		var noise := rng.randf_range(-1.0, 1.0)
		low += alpha * (noise - low)
		samples[i] = (tone + low * 0.45) * envelope * 0.8

	return _finish(samples, false)


## The boulder hitting something: a sharp noise transient over a low body.
static func _impact(seconds: float, root: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var low := 0.0
	var alpha := _lowpass_alpha(2600.0)

	for i: int in frames:
		var t := float(i) / float(MIX_RATE)
		var p := float(i) / float(frames)
		var crack := rng.randf_range(-1.0, 1.0) * exp(-p * 40.0)
		low += alpha * (rng.randf_range(-1.0, 1.0) - low)
		var body := sin(TAU * root * t) * exp(-p * 7.0) * 0.7
		var sub := sin(TAU * root * 0.5 * t) * exp(-p * 4.0) * 0.5
		samples[i] = crack * 0.8 + low * 0.5 * exp(-p * 12.0) + body + sub

	return _finish(samples, false)


## Hands losing the rock: a scrape that rises then gives up.
static func _slip(seconds: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var low := 0.0

	for i: int in frames:
		var p := float(i) / float(frames)
		var envelope := minf(p * 8.0, 1.0) * exp(-p * 2.6)
		var alpha := _lowpass_alpha(lerpf(2600.0, 600.0, p))
		low += alpha * (rng.randf_range(-1.0, 1.0) - low)
		# A slight warble, like skin dragging.
		var warble := 1.0 + sin(p * 90.0) * 0.25
		samples[i] = low * envelope * warble * 2.0

	return _finish(samples, false)


## Thunder: a long, dark, rolling noise bed.
static func _thunder(seconds: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var low := 0.0
	var low2 := 0.0
	var alpha := _lowpass_alpha(260.0)

	for i: int in frames:
		var p := float(i) / float(frames)
		# Fast crack, then a long roll that comes in waves.
		var crack := exp(-p * 26.0)
		var roll := exp(-p * 1.7) * (0.6 + 0.4 * sin(p * 13.0) * sin(p * 5.0))
		low += alpha * (rng.randf_range(-1.0, 1.0) - low)
		low2 += alpha * (low - low2)
		samples[i] = low2 * (crack * 2.5 + roll) * 2.6

	return _finish(samples, false)


## A chime: stacked sines with a bell-like decay. Used for achievements,
## milestones and caches.
static func _chime(frequencies: Array, seconds: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	for i: int in frames:
		var t := float(i) / float(MIX_RATE)
		var p := float(i) / float(frames)
		var value := 0.0
		for n: int in frequencies.size():
			# Notes arrive in sequence, each with its own decay.
			var start := float(n) * 0.07
			if t < start:
				continue
			var local := t - start
			var hz := float(frequencies[n])
			value += sin(TAU * hz * local) * exp(-local * 3.2) * 0.3
			# A quiet octave for sparkle.
			value += sin(TAU * hz * 2.0 * local) * exp(-local * 5.5) * 0.08
		samples[i] = value * minf(p * 200.0, 1.0)

	return _finish(samples, false)


## A UI tick: very short filtered noise. Quiet, dry, no tone.
static func _click(seconds: float, cutoff: float) -> AudioStreamWAV:
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var low := 0.0
	var alpha := _lowpass_alpha(cutoff)

	for i: int in frames:
		var p := float(i) / float(frames)
		low += alpha * (rng.randf_range(-1.0, 1.0) - low)
		samples[i] = low * exp(-p * 30.0) * minf(p * 80.0, 1.0) * 1.4

	return _finish(samples, false)


## MUSIC. One looping drone per zone mood, built from a root, a fifth and a
## wandering upper voice.
##
## This is the most obviously placeholder thing in the game and the first I
## would replace - but a mountain with a slow, cold drone over it is a very
## different place from one in silence, and the crossfade between moods is
## worth hearing even in this form.
static func _drone(mood: String) -> AudioStreamWAV:
	# Root note and character per mood. Low and sparse for the calm zones,
	# dissonant and restless for the violent ones.
	var root := 110.0
	var fifth_ratio := 1.5
	var upper_ratio := 2.0
	var wobble := 0.12
	var brightness := 0.25

	match mood:
		"calm":
			root = 130.81  # C3
			upper_ratio = 2.5
			brightness = 0.35
		"hushed":
			root = 110.0  # A2
			upper_ratio = 2.4
			wobble = 0.08
			brightness = 0.18
		"exposed":
			root = 146.83  # D3
			upper_ratio = 2.25
			brightness = 0.4
		"thin":
			root = 164.81  # E3
			upper_ratio = 3.0
			wobble = 0.06
			brightness = 0.5
		"vast":
			root = 98.0  # G2
			upper_ratio = 3.0
			wobble = 0.05
			brightness = 0.45
		"violent":
			root = 87.31  # F2
			fifth_ratio = 1.414  # a tritone, which is the point
			upper_ratio = 2.828
			wobble = 0.3
			brightness = 0.3
		"serene":
			root = 174.61  # F3
			upper_ratio = 3.0
			wobble = 0.04
			brightness = 0.55
		"weightless":
			root = 65.41  # C2
			upper_ratio = 4.0
			wobble = 0.02
			brightness = 0.6
		_:
			pass

	var seconds := 8.0
	var frames := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(frames)

	for i: int in frames:
		var t := float(i) / float(MIX_RATE)
		# Frequencies chosen so each voice completes a whole number of cycles
		# over the loop, which removes the pitch discontinuity at the seam.
		var value := 0.0
		value += sin(TAU * _loop_hz(root, seconds) * t) * 0.5
		value += sin(TAU * _loop_hz(root * fifth_ratio, seconds) * t) * 0.3
		# The upper voice drifts in and out, so eight seconds does not feel
		# like a two-second loop.
		var drift := 0.5 + 0.5 * sin(TAU * t / seconds)
		value += sin(TAU * _loop_hz(root * upper_ratio, seconds) * t) \
			* brightness * drift
		# A slow detuned beat against the root, for movement.
		value += sin(TAU * _loop_hz(root * (1.0 + wobble * 0.02), seconds) * t) * 0.2
		samples[i] = value * 0.42

	return _finish(samples, true)


## Rounds a frequency so it completes a whole number of cycles in `seconds` -
## the cheapest way to make a tonal loop seamless.
static func _loop_hz(hz: float, seconds: float) -> float:
	var cycles := maxf(1.0, roundf(hz * seconds))
	return cycles / seconds


static func _silence(seconds: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int(seconds * MIX_RATE))
	return _finish(samples, false)


# --- plumbing --------------------------------------------------------------

## One-pole lowpass coefficient for a cutoff in Hz at our mix rate.
static func _lowpass_alpha(cutoff_hz: float) -> float:
	var dt := 1.0 / float(MIX_RATE)
	var rc := 1.0 / (TAU * maxf(cutoff_hz, 1.0))
	return clampf(dt / (rc + dt), 0.0, 1.0)


## Normalise, optionally make the loop seamless, and pack to 16-bit PCM.
static func _finish(samples: PackedFloat32Array, looping: bool) -> AudioStreamWAV:
	var buffer := _blend_loop(samples) if looping else samples
	_normalise(buffer)

	var bytes := PackedByteArray()
	bytes.resize(buffer.size() * 2)
	for i: int in buffer.size():
		var value := int(clampf(buffer[i], -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, value)

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = bytes
	if looping:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = buffer.size() - 1
	return stream


## Make a buffer loop seamlessly, returning a SHORTER buffer.
##
## The standard overlap-add trick: mix the tail into the head on a rising
## ramp, then throw the tail away. What is left starts with the sound that
## used to end it, so the join is continuous. A hard loop point in noise
## clicks once per cycle, which is far more noticeable than the sound itself.
##
## Returns a new array rather than editing in place, because the result is a
## different length - which is the whole mechanism.
static func _blend_loop(samples: PackedFloat32Array) -> PackedFloat32Array:
	var blend := int(float(samples.size()) * LOOP_BLEND)
	if blend < 2 or blend >= samples.size():
		return samples
	var kept := samples.size() - blend
	var out := samples.slice(0, kept)
	for i: int in blend:
		var t := float(i) / float(blend)
		out[i] = out[i] * t + samples[kept + i] * (1.0 - t)
	return out


static func _normalise(samples: PackedFloat32Array) -> void:
	var peak := 0.0
	for value: float in samples:
		peak = maxf(peak, absf(value))
	if peak <= 0.0001:
		return
	var gain := 0.92 / peak
	for i: int in samples.size():
		samples[i] = samples[i] * gain
