extends RefCounted
## How hard it rains, moment by moment: the one value the falling drops, their splashes, the rings and the
## water in the puddles, and the rain's sound all go by (main.gd _level_tick). The game has a single
## strength for each kind of weather (drizzle .22, sunshower .45, rain .6, storm 1), the same from the first
## drop to the last.
##
## 0 to 1: about .1 a drizzle, .2 to .3 light rain, .4 to .55 medium, .65 to .85 heavy, .9 and over a
## thunderstorm's worst.
##
## - With Realistic weather the forecast knows when each spell of rain begins and ends, so each gets a course
##   of its own (_course): a few drops first, building, easing off, a last sprinkle. How hard it gets at its
##   worst is rolled once for the whole spell (forecast.gd event: a drizzle, light, medium or heavy), and neither its
##   course nor its swells go past that; a thunderstorm bursts quickly, slackens, comes on again and trails
##   off into light rain; a sunshower stays light. The sky goes by the same course (sky). It hangs on the hour alone,
##   so it is the same after a loaded save, and a night slept through fills the puddles with the rain it had.
## - Else (the game's own random weather, or one set by hand) the strength comes in over the first
##   part of an hour, swells and slackens, and eases before the change if the game has set the time for one.
## Swells (swell) run over it all. Ponies sheltering and the saved weather go by the game's own as before.

const RAINY := {"rain": "rain", "drizzle": "drizzle", "storm": "storm", "hail": "storm", "snow": "rain", "blizzard": "storm"}
const TAIL := 0.2                # game hours from a spell's end to its last drop
const CATCH_UP := 2.0            # seconds behind the course (real ones), and
const FASTEST := 0.07            # the most it changes in one of them
const SWELL := 0.22              # up to this share more or less
const AHEAD := 0.25              # game hours the clouds thicken before the rain does

## Now: rain and hail, 0 to 1.
var rain := 0.0
var hail := 0.0
## (The tests: holds the strength there, or -1.)
var held := -1.0

var _spells := {}                # a spell's key -> its course: [[hour, strength], ..]
var _start := -1.0               # without the forecast: when this rain began, its kind and its share of the game's
var _kind := ""
var _share := 1.0
var _seen := -1.0                # the clock last time
var _landing := 0.0              # just after a skip of the clock (seconds left)
var _ease := 1.0                 # .. and how far it has eased off before its end
var _full := 0.0                 # how much of the coming in is done


## Each frame. fc: the forecast while it sets the weather, else null. t: game hours; hour: seconds in one.
func tick(weather: Object, fc: Object, seed: int, t: float, hour: float, delta: float) -> void:
	var params: Variant = weather.get("params")
	var p: Dictionary = params if params is Dictionary else {}
	var theirs := float(p.get("rain", 0.0))
	var ice := float(p.get("hail", 0.0))
	var jump := _seen < 0.0 or absf(t - _seen) > 0.5
	var goal := Vector2.ZERO
	if theirs > 0.001 or ice > 0.001:
		if held >= 0.0: goal = Vector2(held, held * ice)
		elif fc != null: goal = mix(at(fc, seed, t), theirs, ice)
		else: goal = _by_hand(weather, t, hour, theirs, ice)
	else: _start = -1.0
	_seen = t
	# (After a skip of the clock or a loaded save the hour's weather comes a moment later: straight to its strength too.)
	if jump: _landing = 0.6
	elif _landing > 0.0: _landing -= delta
	if _landing > 0.0:
		rain = goal.x
		hail = goal.y
		return
	rain = _toward(rain, goal.x, delta)
	hail = _toward(hail, goal.y, delta)


static func _toward(now: float, goal: float, delta: float) -> float:
	var next := move_toward(now, lerpf(now, goal, 1.0 - exp(-delta / CATCH_UP)), FASTEST * delta)
	return goal if absf(next - goal) < 0.0005 else next


## The strength of the spell as rain and hail, by what the game has falling (it is nothing before the game's
## has begun and once it has stopped).
static func mix(strength: float, theirs: float, ice: float) -> Vector2:
	var there := smoothstep(0.0, 0.04, maxf(theirs, ice))
	return Vector2(strength * lerpf(1.0, 0.5, clampf(ice, 0.0, 1.0)), strength * ice) * there


# ------------------------------------------------------------------ with the forecast

## The strength at game hour t by the forecast (0 when dry). (Also right after a spell: its last drops.)
func at(fc: Object, seed: int, t: float) -> float:
	var most := 0.0
	for back: float in [0.0, TAIL]:
		var course := _spell_at(fc, seed, t - back)
		if course.is_empty(): continue
		var e: Dictionary = fc.call("event", t - back) if str(fc.call("_shower", floori((t - back) * float(fc.SHOWER_SLOTS)))) != "hit" else {}
		most = maxf(most, minf(_along(course, t) * (1.0 + SWELL * swell(seed, t)), float(e.get("top", 1.0))))
	return clampf(most, 0.0, 1.0)


## The clouds over a spell of rain at t (cover, density, darkness), or null where there is none: from its base to its
## fullest as the rain comes on, a little ahead of it, and back as it goes.
func sky(fc: Object, seed: int, t: float) -> Variant:
	var e: Dictionary = fc.call("event", t)
	if e.is_empty() or e.snow: return null
	var course := _spell_at(fc, seed, t)
	if course.is_empty(): return null
	var hard := 0.0
	for a: float in [0.0, 0.34, 0.67, 1.0]: hard = maxf(hard, _along(course, t + AHEAD * a) * (1.0 - 0.15 * a))
	return (e.base as Vector3).lerp(e.sky, smoothstep(0.15, 0.85, hard / maxf(float(e.peak), 0.01)))


## The course of the spell of rain that holds t, or [].
func _spell_at(fc: Object, seed: int, t: float) -> Array:
	if t < 0.0: return []
	var slot := floori(t * float(fc.SHOWER_SLOTS))
	if str(fc.call("_shower", slot)) == "hit":
		var key := "s%d" % slot
		if not _spells.has(key): 
			var hour := 1.0 / float(fc.SHOWER_SLOTS)
			_keep(key, _shower(_rng(seed, key), float(slot) * hour, hour, str((fc.call("at", (float(slot) + 0.5) * hour) as Dictionary).kind) == "hail"))
		return _spells[key]
	var i := int(fc.call("_find", t))
	var segs: Array = fc.get("_segs")
	if not RAINY.has(segs[i][2]): return []
	while i > 0 and RAINY.has(segs[i - 1][2]): i -= 1
	var key := "%.2f" % float(segs[i][0])
	if not _spells.has(key):
		var parts: Array = []
		while RAINY.has(segs[i][2]):
			parts.append([float(segs[i][0]), float(segs[i][1]), str(RAINY[segs[i][2]]), str(segs[i][7])])
			i += 1
			if i >= segs.size(): fc.call("_find", float(parts[-1][1]) + 0.01)
		var e: Dictionary = fc.call("event", t)
		_keep(key, _course(_rng(seed, key), parts, str(e.tier), float(e.peak)))
	return _spells[key]


func _keep(key: String, course: Array) -> void:
	if _spells.size() > 60: _spells.clear()
	_spells[key] = course


## (A new forecast: another world, or other settings.)
func forget() -> void:
	_spells.clear()
	_seen = -1.0
	_start = -1.0


static func _rng(seed: int, key: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("bc rain %d %s" % [seed, key])
	return rng


## The course of a spell made of these parts ([from, to, "rain" | "drizzle" | "storm", the forecast's label]), a
## spell of this kind that comes to peak at its worst.
static func _course(rng: RandomNumberGenerator, parts: Array, tier: String, peak: float) -> Array:
	var keys: Array = [[float(parts[0][0]), 0.0]]
	for i in parts.size():
		var a := float(parts[i][0])
		var d := float(parts[i][1]) - a
		var last := i == parts.size() - 1
		var part := str(parts[i][2])
		if part == "storm":
			# A few big drops, then all at once; the core passes, a second one follows; then it lets up.
			var worst := rng.randf_range(0.86, 0.97)
			if i == 0: keys.append([a + minf(d * 0.07, 0.1), rng.randf_range(0.14, 0.2)])
			keys.append([a + d * rng.randf_range(0.27, 0.33), worst])
			keys.append([a + d * rng.randf_range(0.43, 0.49), rng.randf_range(0.5, 0.64)])
			keys.append([a + d * rng.randf_range(0.57, 0.65), worst * rng.randf_range(0.84, 1.0)])
			keys.append([a + d * rng.randf_range(0.78, 0.84), rng.randf_range(0.45, 0.58)])
			keys.append([a + d, 0.07 if last else 0.36])
			continue
		if tier in ["storm", "hail"]:
			# The light rain a thunderstorm trails behind it.
			keys.append([a + d * 0.35, rng.randf_range(0.28, 0.4)])
			keys.append([a + d * 0.7, rng.randf_range(0.16, 0.25)])
		elif part == "drizzle" and i > 0:
			# The last hours of a front.
			keys.append([a + d * rng.randf_range(0.3, 0.45), minf(peak * 0.8, rng.randf_range(0.08, 0.13))])
			keys.append([a + d * rng.randf_range(0.6, 0.75), minf(peak * 0.9, rng.randf_range(0.12, 0.18))])
		elif d < 3.0:
			# An hour or two: up, a lull, on again.
			keys.append([a + d * 0.1, minf(peak * 0.45, 0.16)])
			keys.append([a + d * rng.randf_range(0.27, 0.35), peak])
			keys.append([a + d * rng.randf_range(0.47, 0.54), peak * rng.randf_range(0.62, 0.8)])
			keys.append([a + d * rng.randf_range(0.64, 0.7), peak * rng.randf_range(0.8, 0.98)])
		else:
			# Hours of steady rain.
			keys.append([a + minf(d * 0.1, 0.4), minf(peak * 0.45, 0.1)])
			keys.append([a + d * rng.randf_range(0.3, 0.45), peak])
			keys.append([a + d * rng.randf_range(0.55, 0.62), peak * rng.randf_range(0.6, 0.8)])
			keys.append([a + d * rng.randf_range(0.72, 0.8), peak * rng.randf_range(0.85, 1.0)])
		keys.append([a + d, minf(peak * 0.5, 0.07 if last else 0.16)])
	keys.append([float(parts[-1][1]) + TAIL, 0.0])
	return keys


## A passing shower's, over in well under an hour: light, in the sun; one of hail harder.
static func _shower(rng: RandomNumberGenerator, a: float, d: float, ice: bool) -> Array:
	var hard := rng.randf_range(0.5, 0.75) if ice else rng.randf_range(0.18, 0.32)
	return [[a, 0.0], [a + d * 0.15, 0.09], [a + d * rng.randf_range(0.38, 0.5), hard],
		[a + d * rng.randf_range(0.68, 0.76), hard * rng.randf_range(0.6, 0.85)], [a + d, 0.04], [a + d * 1.12, 0.0]]


## Between its points, level at each.
static func _along(course: Array, t: float) -> float:
	if t <= float(course[0][0]) or t >= float(course[-1][0]): return 0.0
	for i in range(1, course.size()):
		if t < float(course[i][0]):
			return lerpf(float(course[i - 1][1]), float(course[i][1]), smoothstep(float(course[i - 1][0]), float(course[i][0]), t))
	return 0.0


## The rain's coming and going within all this, -1 to 1: over half an hour or so, and quicker over ten minutes.
static func swell(seed: int, t: float) -> float:
	return clampf(1.3 * (0.65 * _wander(seed, t / 0.55) + 0.35 * _wander(seed + 1, t / 0.2)), -1.0, 1.0)


static func _wander(seed: int, x: float) -> float:
	var i := floori(x)
	return lerpf(_draw(seed, i), _draw(seed, i + 1), smoothstep(0.0, 1.0, x - float(i)))


static func _draw(seed: int, i: int) -> float:
	return float(rand_from_seed(hash(Vector2i(seed & 0x7FFFFFFF, i)))[0] & 0xFFFF) / 32767.5 - 1.0


# ------------------------------------------------------------------ without it

func _by_hand(weather: Object, t: float, hour: float, theirs: float, ice: float) -> Vector2:
	var kind := str(weather.get("kind"))
	if _start < 0.0:
		_start = t
		# (Set at once, by a key or a loaded save: in full swing.)
		_full = 1.0 if float(weather.get("_blend")) >= 1.0 else 0.0
		_kind = ""
		_ease = 1.0
	var falling := RAINY.has(kind) or kind == "sunshower"
	if falling and kind != _kind:
		_kind = kind
		var r := randf()
		match kind:
			"sunshower": _share = randf_range(0.4, 0.7)
			"rain": _share = randf_range(0.35, 0.5) if r < 0.35 else (randf_range(0.65, 0.92) if r < 0.77 else randf_range(1.1, 1.35))
			"drizzle": _share = randf_range(0.45, 0.8)
			_: _share = 1.0
	var come := maxf(_full, smoothstep(0.0, 0.7, t - _start))
	var strength := maxf(theirs, ice) * _share * lerpf(0.3, 1.0, come)
	# A storm's cores: it slackens to half and comes on again.
	if kind in ["storm", "hail"]: strength *= 0.76 + 0.24 * sin((t - _start) * TAU / 1.1 + 0.6)
	# The change to come: easing off over the last part of an hour. (Once it has come, _next_change is the next
	# weather's: the rain stays as it was, and goes with the game's.)
	var left: Variant = weather.get("_next_change")
	if falling: _ease = lerpf(0.3, 1.0, smoothstep(0.0, 0.7, float(left) / maxf(hour, 1.0))) if left is float and str(weather.get("_pinned")) == "" else 1.0
	return mix(strength * _ease * (1.0 + SWELL * swell(7, t)), theirs, ice).clampf(0.0, 1.0)
