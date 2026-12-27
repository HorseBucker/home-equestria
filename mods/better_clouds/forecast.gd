extends RefCounted
## The forecast of Realistic weather (Better Clouds). The game picks a new
## weather every few real minutes at random, the same odds all day and from day to day. Real weather
## comes in systems that take days to pass: fair spells under high pressure, then a warm front (high
## cirrus first, a veil thickening into a grey sheet, hours of steady rain, drizzle), a mild grey
## warm sector, a cold front (a short burst of heavy rain or a thunderstorm, wind), and behind it
## a fresh, showery day before the next fair spell. In summer, some spells end in hot days with
## afternoon thunderstorms instead. Fog and mist form on calm, clear nights in a fair spell, most in
## autumn and winter, and lift a few hours after sunrise. In winter the rain falls as snow.
##
## Everything is worked out from game hours since day 0 (t), the same on every run and after a nap or
## a loaded save. The systems are laid end to end from t = 0, each from its own seeded draw; the
## season at each system's start (season_of) picks its kind and lengths. at(t) gives the weather
## kind the game should show then, how much high cirrus and mid-level cloud there is (0..1), and a
## label for the log; day_type(day) gives the Diurnal Cycle's kind of day for a calendar day.
##
## Frequencies (simulate() in the lab, BETTER_CLOUDS_LAB_FORECAST): rain, drizzle or snow falls in
## about 5% of hours, on about a third of days (nights and brief showers counted); by day about a
## quarter of days are sun and cloud, an eighth grey and dry, two fifths fair. frequency (the game's
## Weather frequency setting) stretches the fair spells (2: half as long; 0: no rain at all, the wet
## weathers turn cloudy).

## [start hour, end hour, kind, cirrus from, cirrus to, alto from, alto to, label, wind from (compass
## degrees, 0 = +z), wind strength (the game's cloud wind multiplier: 1 its usual breeze)]
var _segs: Array = []
## The wind for the segments _add lays next: [from, strength].
var _wind := [270.0, 1.0]
var _end := 0.0
var _systems := 0
var _season_of: Callable
var _season_last := "spring"
var _frequency := 1.0
var _key := ""
## This world's own weather (main.gd keeps one per save): every draw mixes it in.
var weather_seed := 0

## How long a fair spell lasts, in days, by season.
const HIGH_DAYS := {"spring": [3.0, 5.5], "summer": [3.5, 6.5], "autumn": [3.0, 5.5], "winter": [3.0, 5.5]}
## A new world's first fair spell is at least this long (days), and what ends it is never a thunderstorm.
const FIRST_DAYS := 4.5
## Of the spells that follow a fair one: hot thundery days (summer), a cold front alone (a trough:
## showers without the long rain before), the rest a whole frontal system.
const STORM_DAYS := {"spring": 0.05, "summer": 0.18, "autumn": 0.03, "winter": 0.0}
const TROUGH := {"spring": 0.3, "summer": 0.2, "autumn": 0.2, "winter": 0.25}
## Or a front that comes to nothing here: the same high cloud and greying sky, a dull day, no rain. So
## neither is every grey sky followed by rain, nor every fair spell ended by it.
const DRY_FRONT := {"spring": 0.3, "summer": 0.32, "autumn": 0.3, "winter": 0.3}
## Fair spells with a dull stretch in them (a sheet of low cloud that drifts in, stays most of a day
## and breaks up again, dry).
const DULL := {"spring": 0.3, "summer": 0.2, "autumn": 0.4, "winter": 0.4}
## .. and this many of those let a drizzle or a light rain go, for less than an hour.
const DULL_RAIN := 0.55
## The day behind a cold front is a showery one this often, else just sun and cloud.
const SHOWERY := 0.4
## A cold front's burst: a thunderstorm (or in winter a blizzard) this often, else plain rain. After two weeks
## or more without a storm the next front is likelier to bring one (_front_storm), so a season seldom passes with none.
const FRONT_STORM := {"spring": 0.12, "summer": 0.3, "autumn": 0.08, "winter": 0.15}
const STORM_DUE := 0.5
var _last_storm := 0.0           # when the last one laid ended
## Mornings in a fair spell that start in fog or mist (after a clear, calm night).
const FOG_MORNING := {"spring": 0.2, "summer": 0.08, "autumn": 0.45, "winter": 0.35}
## The Diurnal Cycle's kind of day in a fair spell, by season (the day after a front is fresh: "blue").
const HIGH_DAY_TYPES := {
	"spring": {"fair": 2.5, "partly": 3.0, "settled": 1.5, "blue": 1.2, "building": 0.4},
	"summer": {"fair": 3.0, "partly": 2.5, "settled": 0.8, "blue": 1.5, "building": 0.9},
	"autumn": {"fair": 2.0, "partly": 2.5, "settled": 2.0, "blue": 1.0},
	"winter": {"fair": 1.5, "partly": 2.0, "settled": 2.5, "blue": 1.2},
}
const WET := ["rain", "drizzle", "storm", "snow", "blizzard", "hail", "sunshower"]


## season_of(day: int) -> String, the game's season for a calendar day ("" once its world is gone). frequency: the game's
## Weather frequency setting. key: anything that changes the seasons (their length, the F1 offset):
## a new key lays the systems out again.
func setup(season_of: Callable, frequency: float, key: String, seed := 0) -> void:
	_season_of = season_of
	key += " seed %d" % seed
	weather_seed = seed
	if key != _key or not is_equal_approx(frequency, _frequency):
		_key = key
		_frequency = frequency
		_segs.clear()
		_events.clear()
		_last_storm = 0.0
		_end = 0.0
		_systems = 0


## The weather at game hour t (since day 0): {kind, cirrus, alto, label}.
func at(t: float) -> Dictionary:
	var i := _find(t)
	var s: Array = _segs[i]
	var f := clampf((t - float(s[0])) / maxf(float(s[1]) - float(s[0]), 0.001), 0.0, 1.0)
	var out := {"kind": s[2], "cirrus": lerpf(s[3], s[4], f), "alto": lerpf(s[5], s[6], f), "label": s[7],
		"wind_from": float(s[8]), "wind": float(s[9])}
	var day := floori(t / 24.0)
	var h := t - float(day) * 24.0
	var season := _season(day)
	# Fog and mist on the mornings of a fair spell, when the night before was in it too.
	if s[7] == "high" and h >= 2.0 and h < 11.0 and float(s[0]) <= float(day) * 24.0 - 3.0:
		var r := _hash01("fog", day)
		if r < float(FOG_MORNING.get(season, 0.2)):
			var start := 2.0 + _hash01("fog start", day) * 3.0
			var lift := 7.5 + _hash01("fog lift", day) * 2.5
			if h >= start and h < lift:
				out.kind = "fog" if r < float(FOG_MORNING.get(season, 0.2)) * 0.45 else "mist"
				out.label = "fog morning"
				out.wind = 0.3   # (fog forms only in still air)
	# A fair spell's own high cloud (_fair_sky), easing from one day's to the next's through the evening.
	if s[7] in ["high", "clearing"]:
		var high := _fair_sky(day).lerp(_fair_sky(day + 1), smoothstep(16.0, 24.0, h))
		out.cirrus = maxf(float(out.cirrus), high.x)
		out.alto = maxf(float(out.alto), high.y)
	# (Under a broken sky the rain comes with gaps of blue above it too: the high sheet thins out, from the
	# grey hours before it on.)
	var e := _event_near(i)
	var thin := 0.0
	for near: Dictionary in [e, _event_of(i - 1) if i > 0 else {}, _event_of(i - 2) if i > 1 else {}]:
		if near.is_empty() or float(near.thin) <= 0.0: continue
		thin = maxf(thin, float(near.thin) * smoothstep(float(near.from) - 5.0, float(near.from) - 1.0, t) * (1.0 - smoothstep(float(near.to), float(near.to) + 3.0, t)))
	if thin > 0.0:
		out.cirrus = lerpf(float(out.cirrus), minf(float(out.cirrus), 0.35), thin)
		out.alto = lerpf(float(out.alto), minf(float(out.alto), 0.25), thin)
	# Showers behind a cold front: by day, brief ones drift through (cells(): each is a heap of
	# cloud passing over, with the sun out around it: the game's sunshower).
	var shower := _shower(floori(t * SHOWER_SLOTS))
	if shower == "hit":
		var slot := floori(t * SHOWER_SLOTS)
		var spring_hail := season == "spring" and _hash01("hail", slot) < 0.06
		out.kind = "snow" if season == "winter" else ("hail" if spring_hail else "sunshower")
		out.label = "shower"
		out.wind = float(out.wind) * 1.4   # (the gust under a shower)
	# Rain or snow by the season of the hour itself (a system laid out in late winter runs on into
	# spring, one from late autumn into winter).
	if season == "winter":
		out.kind = {"rain": "snow", "drizzle": "snow", "storm": "blizzard", "sunshower": "snow", "hail": "snow"}.get(out.kind, out.kind)
	else:
		out.kind = {"snow": "rain", "blizzard": "storm"}.get(out.kind, out.kind)
	# The game's kind for the rain that has been rolled: a light day is its drizzle (ponies stay out in it).
	if out.kind == "rain" and s[2] in SPELL and not e.is_empty():
		if e.tier in ["drizzle", "light"]: out.kind = "drizzle"
		elif e.tier == "heavy": out.shown = "downpour"   # (the schedule in Town Hall)
	if _frequency <= 0.0 and out.kind in WET + ["gathering"]: out.kind = "cloudy"
	return out


## Shower slots: 40 minutes each (1.5 an hour). A slot in a showery spell's daytime rolls a shower
## that passes overhead ("hit"), one that passes a few kilometres to the side ("near"), or none.
const SHOWER_SLOTS := 1.5
func _shower(slot: int) -> String:
	var ts := (float(slot) + 0.5) / SHOWER_SLOTS
	var day := floori(ts / 24.0)
	var h := ts - float(day) * 24.0
	if h < 10.0 or h >= 19.0: return ""
	if _segs.is_empty() or _end <= ts: _find(ts)
	var label := str(_segs[_find(ts)][7])
	var r := _hash01("shower", slot)
	var f := clampf(_frequency, 0.0, 1.5)
	if label == "showery":
		if r < 0.14 * f: return "hit"
		if r < 0.45 * f: return "near"
	elif label in ["high", "humid"] and h >= 13.0 and h < 18.0 and day_type(day) == "building" and _season(day) in ["spring", "summer"]:
		# A fair day's tallest cumulus now and then lets a brief, light shower go (never a storm).
		if r < 0.03 * f: return "hit"
		if r < 0.1 * f: return "near"
	return ""


# ------------------------------------------------------------------ each spell of rain

## Every spell of rain has a peak of its own, rolled once (by when it begins, so it is the same after a loaded
## save): one stays a drizzle or light rain from first to last, one builds to a middling rain, one to a
## downpour. How long it lasts decides what it can be (hours, up to: odds of drizzle, light, medium, heavy):
## nothing short comes down hard. Thunderstorms and hail are laid as such (_lay_system), a passing
## shower in the sun is its own thing (_shower).
const SPELL := ["rain", "drizzle", "storm", "hail", "snow", "blizzard"]
const TIERS := ["drizzle", "light", "medium", "heavy"]
const PEAKS := [[1.0, [0.35, 0.65, 0.0, 0.0]], [1.4, [0.1, 0.45, 0.45, 0.0]], [3.0, [0.03, 0.11, 0.25, 0.61]], [INF, [0.12, 0.26, 0.28, 0.34]]]
## How hard each is at its worst (rain_level.gd's strength), and what its swells never pass.
const PEAK := {"drizzle": Vector2(0.08, 0.13), "light": Vector2(0.21, 0.3), "medium": Vector2(0.42, 0.54), "heavy": Vector2(0.7, 0.85)}
const TOP := {"drizzle": 0.15, "light": 0.34, "medium": 0.6, "heavy": 0.9, "storm": 1.0, "hail": 1.0}
var _events: Dictionary = {}     # a spell's first segment -> it

## The spell of rain (or snow) over hour t, or {}: {from, to, tier, peak, top, look, thin (0..1: how far the
## high cloud opens), base and sky (the clouds as it sets in and at its worst: cover, density, darkness), snow}.
func event(t: float) -> Dictionary:
	if t < 0.0: return {}
	return _event_of(_find(t))


func _event_of(i: int) -> Dictionary:
	if not _segs[i][2] in SPELL: return {}
	while i > 0 and _segs[i - 1][2] in SPELL: i -= 1
	if _events.has(i): return _events[i]
	var from := float(_segs[i][0])
	var kinds := {}
	var j := i
	while _segs[j][2] in SPELL:
		kinds[_segs[j][2]] = true
		if j + 1 >= _segs.size(): _find(float(_segs[j][1]) + 0.01)
		j += 1
	var to := float(_segs[j - 1][1])
	var key := roundi(from * 100.0)
	var tier := "storm" if kinds.has("storm") or kinds.has("blizzard") else ("hail" if kinds.has("hail") else "")
	if tier == "":
		for row: Array in PEAKS:
			if to - from > float(row[0]): continue
			var pick := _hash01("rain peak", key)
			for k in TIERS.size():
				pick -= float(row[1][k])
				if pick <= 0.0 or k == TIERS.size() - 1:
					tier = TIERS[k]
					break
			break
	var out := {"from": from, "to": to, "tier": tier, "top": float(TOP[tier]), "snow": _season(floori(from / 24.0)) == "winter"}
	out.peak = lerpf(PEAK[tier].x, PEAK[tier].y, _hash01("rain peak size", key)) if PEAK.has(tier) else 0.9
	# (Out of a dull day's grey sheet: mostly without gaps.)
	var look := _hash01("rain look", key)
	if str(_segs[i][7]) == "dull": look = lerpf(0.42, 1.0, look)
	out.merge(sky_for(tier, look, _hash01("rain cover", key), _hash01("rain grey", key)))
	_events[i] = out
	return out


## The spell segment i belongs to, leads up to (the grey hours before it) or follows at once.
func _event_near(i: int) -> Dictionary:
	if _segs[i][2] in SPELL: return _event_of(i)
	var j := i
	while _segs[j][2] in ["cloudy", "gathering"] and j < i + 3:
		if j + 1 >= _segs.size(): _find(float(_segs[j][1]) + 0.01)
		j += 1
	if _segs[j][2] in SPELL: return _event_of(j)
	return _event_of(i - 1) if i > 0 else {}


## The sky over a spell of rain, by its peak and three draws. A drizzle or a light rain falls more often than not
## out of a broken sky with bright gaps in it, else from a thin pale sheet or a plain grey one; a
## middling rain has the sky mostly shut; a downpour and a storm pack it, dark and deep.
static func sky_for(tier: String, look: float, cover: float, grey: float) -> Dictionary:
	match tier:
		"drizzle", "light":
			var more := 0.02 if tier == "light" else 0.0
			var sky := Vector3(lerpf(0.5, 0.56, cover) + more, 1.35, lerpf(0.14, 0.26, grey))
			var name := "broken"
			if look > 0.85:
				sky = Vector3(lerpf(0.61, 0.65, cover) + more, 1.45, lerpf(0.34, 0.42, grey))
				name = "grey"
			elif look > 0.6:
				sky = Vector3(lerpf(0.61, 0.65, cover) + more, 1.2, lerpf(0.12, 0.2, grey))
				name = "pale"
			return {"look": name, "thin": 1.0 if name == "broken" else 0.0, "sky": sky, "base": sky - Vector3(0.03, 0.05, 0.02)}
		"medium":
			var sky := Vector3(lerpf(0.85, 0.89, cover), lerpf(1.7, 1.85, cover), lerpf(0.42, 0.54, grey))
			return {"look": "full", "thin": 0.0, "sky": sky, "base": Vector3(0.82, 1.55, 0.38)}
		"heavy":
			return {"look": "packed", "thin": 0.0, "sky": Vector3(lerpf(0.93, 0.95, cover), lerpf(2.0, 2.2, cover), lerpf(0.7, 0.8, grey)), "base": Vector3(0.88, 1.8, 0.56)}
		"hail":
			return {"look": "packed", "thin": 0.0, "sky": Vector3(0.93, 2.2, 0.8), "base": Vector3(0.9, 2.0, 0.66)}
	return {"look": "packed", "thin": 0.0, "sky": Vector3(0.97, 2.4, 0.9), "base": Vector3(0.92, 2.1, 0.7)}


## The daylight under such a sky, as the game has it for its own weathers of that cover: (sun, overcast).
const LIGHT := [[0.42, 1.0, 0.05], [0.55, 0.92, 0.16], [0.68, 0.75, 0.3], [0.8, 0.5, 0.6], [0.9, 0.3, 0.85], [0.97, 0.12, 1.0]]
static func light_for(shape: Vector3) -> Vector2:
	for k in range(1, LIGHT.size()):
		if shape.x > float(LIGHT[k][0]) and k < LIGHT.size() - 1: continue
		var f := clampf((shape.x - float(LIGHT[k - 1][0])) / (float(LIGHT[k][0]) - float(LIGHT[k - 1][0])), 0.0, 1.0)
		return Vector2(lerpf(LIGHT[k - 1][1], LIGHT[k][1], f), lerpf(LIGHT[k - 1][2], LIGHT[k][2], f))
	return Vector2(1.0, 0.0)


## The weather's edge on its way at hour t, or {} when none is: {edge_t (the hour it passes
## overhead), approach (hours it is seen coming), reach (metres out it shows first), shape (the
## clouds beyond it: cover, density, darkness), width (metres), from (the
## compass bearing it comes from)}. A warm front's grey rain deck (seen from the start of the
## lowering sky), a cold front's darker band (five hours ahead), and behind the cold front
## the clear sky (while its burst falls). Kept for an hour after it passes, so the game's own sky
## (blending to the new weather) takes over unseen.
func front(t: float) -> Dictionary:
	var i := _find(t)
	var best := {}
	for j in range(maxi(i - 3, 1), i + 6):
		if j >= _segs.size(): _find(float(_segs[_segs.size() - 1][1]) + 1.0)
		if j >= _segs.size(): break
		var seg: Array = _segs[j]
		var prev: Array = _segs[j - 1]
		var edge_t := float(seg[0])
		var e := {}
		if seg[7] == "warm front" and prev[2] == "gathering":
			var lower := edge_t
			for k in range(j - 1, maxi(j - 4, 0), -1):
				if _segs[k][7] in ["lowering", "warm front"]: lower = float(_segs[k][0])
			e = {"approach": maxf(edge_t - lower, 2.0), "reach": 30000.0, "shape": _front_shape(j, Vector3(0.9, 1.9, 0.62)), "width": 8000.0}
		elif seg[7] == "cold front" and prev[2] == "gathering":
			e = {"approach": 5.0, "reach": 30000.0, "shape": _front_shape(j, Vector3(0.95, 2.3, 0.85)), "width": 8000.0}
		elif seg[7] == "fresh" and prev[7] == "cold front":
			e = {"approach": maxf(float(prev[1]) - float(prev[0]), 1.0), "reach": 12000.0, "shape": Vector3(0.4, 1.0, 0.05), "width": 3000.0}
		if e.is_empty() or t < edge_t - float(e.approach) or t > edge_t + 1.0: continue
		if best.is_empty() or absf(edge_t - t) < absf(float(best.edge_t) - t):
			e.edge_t = edge_t
			e.from = float(seg[8])
			best = e
	return best


## A front's band of cloud: no thicker or darker than the rain it brings.
func _front_shape(j: int, most: Vector3) -> Vector3:
	var e := _event_of(j)
	return most if e.is_empty() or e.snow else most.min(e.sky)


## The shower and thunderstorm cells near hour t (within hours either side): [{key, mid (the
## hour its middle passes), span (hours its rain falls on you), radius (m), strength (0..1),
## side (metres it passes to the side), from (compass bearing), build (hours it grows before that)}].
const STORM_BUILD := 5.0
func cells(t: float, hours := 3.5) -> Array:
	var out: Array = []
	var k0 := floori((t - hours) * SHOWER_SLOTS)
	for k in range(k0, floori((t + hours) * SHOWER_SLOTS) + 1):
		var kind := _shower(k)
		if kind == "": continue
		var mid := (float(k) + 0.5) / SHOWER_SLOTS
		var side := 0.0
		if kind == "near": side = (4000.0 + 9000.0 * _hash01("shower side", k)) * (1.0 if _hash01("shower left", k) < 0.5 else -1.0)
		out.append({"key": "s%d" % k, "mid": mid, "span": 1.0 / SHOWER_SLOTS, "radius": 1800.0 + 1000.0 * _hash01("shower size", k),
			"build": 2.3, "strength": 0.65 + 0.25 * _hash01("shower strength", k), "side": side, "from": float(_segs[_find(mid)][8])})
	# Thunderstorms: the storm and the rain after it, overhead.
	var i := _find(t)
	for j in range(maxi(i - 4, 0), i + 6):
		if j >= _segs.size(): break
		var seg: Array = _segs[j]
		if seg[7] != "storm day" or not (seg[2] in ["storm", "hail"]): continue
		var end := float(seg[1])
		if j + 1 < _segs.size() and _segs[j + 1][7] == "storm day": end = float(_segs[j + 1][1])
		var mid := (float(seg[0]) + end) * 0.5
		if absf(mid - t) > (end - float(seg[0])) * 0.5 + 0.5 + STORM_BUILD: continue
		out.append({"key": "t%d" % roundi(float(seg[0]) * 100.0), "mid": mid, "span": end - float(seg[0]), "radius": 4500.0,
			"build": STORM_BUILD, "strength": 1.0, "side": 0.0, "from": float(seg[8])})
	return out


## The slow build-up to rain or a storm at hour t, or {}: the grey ("cloudy") and then gathering
## hours before it. {start, hours (the stretch t is in), from, to (the weather at either end), shape
## (cover, density, darkness at its end), from_shape (at its start, if not the weather's own)}. The
## cover climbs steadily through it all: the game's steps (cloudy, gathering, storm) each came in
## quickly and then stood still, so a storm's whole sky closed within its last hour (player
## report, 2026-12-15). The sky shuts to the eye between covers of about 0.7 and 0.8, so the grey
## hours already lead into that.
const RUN_UP_GREY := ["storm day", "prefrontal", "lowering"]
const RUN_UP_HALF := Vector3(0.77, 1.5, 0.33)
func run_up(t: float) -> Dictionary:
	if _frequency <= 0.0: return {}
	var i := _find(t)
	if i == 0: return {}
	var s: Array = _segs[i]
	var from := str(_segs[i - 1][2])
	var to := str(s[2])
	if not (to == "gathering" or (to == "cloudy" and s[7] in RUN_UP_GREY)): return {}
	var out := {"start": float(s[0]), "hours": float(s[1]) - float(s[0]), "from": from, "to": to, "shape": RUN_UP_HALF}
	if to == "gathering":
		if from == "cloudy" and _segs[i - 1][7] in RUN_UP_GREY: out.from_shape = RUN_UP_HALF
		_find(float(s[1]) + 0.01)
		out.shape = Vector3(0.94, 2.2, 0.75) if str(_segs[i + 1][2]) in ["storm", "hail", "blizzard"] else Vector3(0.88, 1.8, 0.56)
	# Rain that stays light needs no storm's sky ahead of it: it greys only as far as that rain's own.
	var e := _event_near(i)
	if not e.is_empty() and not e.snow and float(e.from) > t and e.tier in ["drizzle", "light", "medium"]:
		var base: Vector3 = e.base
		var half := RUN_UP_HALF.min(base - Vector3(0.05, 0.1, 0.06))
		if out.has("from_shape"): out.from_shape = half
		out.shape = base if to == "gathering" else half
		out.light = light_for(out.shape)
	return out


## The high cloud of a fair day (cirrus, mid-level cloudlets): over a third of them have none, the others
## a little: wisps, a few groups of cloudlets, or some of both. (Most had none at all, and sunny days
## looked empty: player report, 2026-12-17.)
func _fair_sky(day: int) -> Vector2:
	var r := _hash01("fair sky", day)
	var a := _hash01("fair sky cirrus", day)
	var b := _hash01("fair sky cloudlets", day)
	if r < 0.38: return Vector2.ZERO
	if r < 0.63: return Vector2(0.3 + 0.35 * a, 0.0)
	if r < 0.81: return Vector2(0.15 * a, 0.35 + 0.25 * b)
	return Vector2(0.25 + 0.3 * a, 0.3 + 0.25 * b)


## The Diurnal Cycle's kind for a calendar day (from the system over its early afternoon).
func day_type(day: int) -> String:
	var s: Array = _segs[_find(float(day) * 24.0 + 13.0)]
	match s[7]:
		"high":
			return _weighted(HIGH_DAY_TYPES.get(_season(day), HIGH_DAY_TYPES["spring"]), _hash01("day type", day))
		"fresh": return "blue"
		"ridge", "veil", "lowering", "dull": return "settled"
		"clearing", "unsettled", "thickening", "humid": return "partly"
		"showery", "sultry", "storm day", "anvil", "prefrontal": return "building"
	return "fair"


func _find(t: float) -> int:
	t = maxf(t, 0.0)
	while _end <= t: _lay_system()
	# Binary search for the segment holding t.
	var lo := 0
	var hi := _segs.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if float(_segs[mid][0]) <= t: lo = mid
		else: hi = mid - 1
	return lo


func _season(day: int) -> String:
	var season := str(_season_of.call(day)) if _season_of.is_valid() else ""
	if season != "":
		_season_last = season
		return season
	# (The world it was for is gone, the next one not here yet: a guess till then, and all laid out again by setup.)
	_key = ""
	return _season_last


## A draw 0..1 for (salt, n). (Through a seeded generator: Godot's string hash of "salt 41" and
## "salt 42" differ only in their last bits, and neighbouring slots drew nearly the same value.)
func _hash01(salt: String, n: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("bc forecast %d %s %d" % [weather_seed, salt, n])
	return rng.randf()


func _weighted(weights: Dictionary, r: float) -> String:
	var total := 0.0
	for k: String in weights: total += float(weights[k])
	var pick := r * total
	for k: String in weights:
		pick -= float(weights[k])
		if pick <= 0.0: return k
	return weights.keys()[0]


func _add(hours: float, kind: String, c0: float, c1: float, a0: float, a1: float, label: String) -> void:
	if hours <= 0.0: return
	_segs.append([_end, _end + hours, kind, c0, c1, a0, a1, label, fposmod(float(_wind[0]), 360.0), float(_wind[1])])
	_end += hours


## The next system: a fair spell, then what ends it.
func _lay_system() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("bc forecast %d system %d" % [weather_seed, _systems])
	_systems += 1
	var season := _season(floori(_end / 24.0))
	var winter := season == "winter"
	var precip := "snow" if winter else "rain"
	# The fair spell (longer with rarer weather), its last day the ridge ahead of what comes.
	var span: Array = HIGH_DAYS.get(season, HIGH_DAYS["spring"])
	var days := rng.randf_range(float(span[0]), float(span[1])) / clampf(_frequency, 0.25, 4.0)
	var next := rng.randf()
	if _systems == 1:
		days = maxf(days, FIRST_DAYS)
		next = maxf(next, float(STORM_DAYS.get(season, 0.0)))
	var storm_days := next < float(STORM_DAYS.get(season, 0.0))
	var trough := not storm_days and next < float(STORM_DAYS.get(season, 0.0)) + float(TROUGH.get(season, 0.2))
	var dry := not storm_days and not trough and next > 1.0 - float(DRY_FRONT.get(season, 0.2))
	# (Every spell of rain is foreshadowed for most of a day: no fair sky turns to rain within hours.)
	var ridge := rng.randf_range(14.0, 24.0)
	if storm_days: ridge = 0.0   # (_lay_storm_days lays its own humid lead-in)
	# Wind: light under the fair spell (mostly from the west, some from the east); ahead of a warm
	# front it backs to the south and freshens, veers south-west in the warm sector, and swings
	# round to the north-west behind the cold front, strong and gusty, easing as it clears.
	var prevailing := 270.0 + rng.randf_range(-60.0, 60.0) if rng.randf() < 0.75 else 90.0 + rng.randf_range(-45.0, 45.0)
	_wind = [prevailing, rng.randf_range(0.55, 0.9)]
	var fair := maxf(days * 24.0 - ridge, 12.0)
	if fair > 44.0 and rng.randf() < float(DULL.get(season, 0.4)):
		# A dull stretch: it drifts in on a day with a little more high cloud, and breaks up into one of
		# sun and cloud.
		var dull := rng.randf_range(10.0, 22.0)
		var before := rng.randf_range(16.0, fair - dull - 8.0)
		_add(before, "clear", 0.0, 0.1, 0.0, 0.0, "high")
		var wet := 0.5 + 0.5 * _hash01("dull rain long", _systems)
		if not winter and _hash01("dull rain", _systems) < DULL_RAIN:
			# Now and then a brief drizzle out of it.
			var until := (dull - wet) * lerpf(0.35, 0.75, _hash01("dull rain at", _systems))
			_add(until, "cloudy", 0.2, 0.2, 0.3, 0.25, "dull")
			_add(wet, "drizzle", 0.2, 0.2, 0.25, 0.25, "dull")
			_add(dull - wet - until, "cloudy", 0.2, 0.2, 0.25, 0.2, "dull")
		else: _add(dull, "cloudy", 0.2, 0.2, 0.3, 0.2, "dull")
		var clearing := minf(rng.randf_range(8.0, 14.0), fair - before - dull)
		_add(clearing, "clear", 0.2, 0.1, 0.3, 0.0, "clearing")
		_add(fair - before - dull - clearing, "clear", 0.0, 0.1, 0.0, 0.0, "high")
	else:
		_add(fair, "clear", 0.0, 0.1, 0.0, 0.0, "high")
	if storm_days:
		_lay_storm_days(rng, season)
		return
	if dry:
		# The high cloud thickens as ahead of any front, the sky greys over for half a day or more, and
		# it breaks up again without a drop.
		_wind = [210.0 + rng.randf_range(-25.0, 25.0), 0.9]
		_add(ridge, "clear", 0.1, 0.7, 0.0, 0.4, "ridge")
		_add(rng.randf_range(9.0, 22.0), "cloudy", 0.7, 0.4, 0.5, 0.4, "dull")
		_wind = [280.0 + rng.randf_range(-25.0, 25.0), 1.0]
		_add(rng.randf_range(12.0, 24.0), "clear", 0.4, 0.15, 0.4, 0.1, "clearing")
		return
	if trough:
		# A cold front alone: the day before, cirrus and a mid-level layer drift in ahead of it and the
		# wind backs; then the cumulus thickens into a broken grey sky for hours before it arrives.
		_wind = [210.0 + rng.randf_range(-20.0, 20.0), 0.9]
		_add(ridge, "clear", 0.1, 0.5, 0.0, 0.45, "unsettled")
	else:
		# The warm front: cirrus streaks thicken into a veil (with its halo), the mid-level sheet slides
		# in beneath, the sky lowers and greys, hours of steady rain, then drizzle.
		_wind = [200.0 + rng.randf_range(-20.0, 20.0), 0.9]
		_add(ridge, "clear", 0.1, 0.7, 0.0, 0.25, "ridge")
		_wind = [170.0 + rng.randf_range(-20.0, 20.0), 1.1]
		_add(rng.randf_range(4.0, 6.0), "clear", 0.7, 1.0, 0.25, 0.7, "veil")
		_wind = [160.0 + rng.randf_range(-20.0, 20.0), 1.3]
		_add(rng.randf_range(3.0, 5.0), "cloudy", 1.0, 1.0, 0.7, 1.0, "lowering")
		_add(rng.randf_range(1.5, 3.0), "gathering", 1.0, 1.0, 1.0, 1.0, "warm front")
		_wind = [170.0 + rng.randf_range(-20.0, 20.0), 1.5]
		_add(rng.randf_range(4.0, 8.0), precip, 1.0, 1.0, 1.0, 1.0, "warm front")
		_wind = [200.0 + rng.randf_range(-15.0, 15.0), 1.2]
		_add(rng.randf_range(1.0, 4.0), "snow" if winter else "drizzle", 0.8, 0.6, 1.0, 0.8, "warm front")
		# The warm sector: mild and grey (in summer, humid and fair).
		_wind = [225.0 + rng.randf_range(-15.0, 15.0), 1.2]
		var sector := rng.randf_range(4.0, 16.0)
		if season == "summer" and rng.randf() < 0.5: _add(sector, "clear", 0.5, 0.3, 0.4, 0.2, "humid")
		else: _add(sector, "cloudy", 0.6, 0.4, 0.8, 0.5, "warm sector")
	# The cold front: the sky ahead of it fills with heaped, greying cloud for hours, gathers, then
	# a short burst, then wind and a sharp clearing.
	_wind = [230.0 + rng.randf_range(-20.0, 20.0), 1.2]
	_add(rng.randf_range(4.0, 6.0), "cloudy", 0.4, 0.4, 0.5, 0.5, "prefrontal")
	_add(rng.randf_range(2.0, 3.0), "gathering", 0.4, 0.3, 0.5, 0.4, "cold front")
	var burst := "storm" if rng.randf() < _front_storm(season) else precip
	if winter and burst == "storm": burst = "blizzard"
	_wind = [260.0 + rng.randf_range(-15.0, 15.0), 1.9]
	_add(_burst(rng.randf_range(1.0, 2.5), burst), burst, 0.3, 0.2, 0.3, 0.1, "cold front")
	_wind = [300.0 + rng.randf_range(-20.0, 20.0), 1.6]
	_add(rng.randf_range(2.0, 4.0), "windy", 0.1, 0.0, 0.1, 0.0, "fresh")
	# Behind it: a showery day of building cumulus (brief showers, see at()), or a dry one of sun and
	# cloud, then fair again.
	_wind = [300.0 + rng.randf_range(-25.0, 25.0), 1.25]
	if rng.randf() < SHOWERY: _add(rng.randf_range(12.0, 26.0), "clear", 0.05, 0.1, 0.0, 0.1, "showery")
	else: _add(rng.randf_range(12.0, 26.0), "clear", 0.1, 0.2, 0.1, 0.2, "clearing")


func _front_storm(season: String) -> float:
	if _systems == 1: return 0.0
	var usual := float(FRONT_STORM.get(season, 0.2))
	return usual if season == "winter" else maxf(usual, STORM_DUE * smoothstep(14.0, 24.0, (_end - _last_storm) / 24.0))


## How long a cold front's burst lasts: a thunderstorm at least an hour and a half.
func _burst(hours: float, kind: String) -> float:
	if kind != "storm": return hours
	hours = maxf(hours, 1.5)
	_last_storm = _end + hours
	return hours


## Hot, thundery days: fair and building through the morning, a thunderstorm in the afternoon, its
## anvil spreading as cirrus into the evening, a clear night; one day, now and then two, then a
## fair spell again or the breakdown (a cold front).
func _lay_storm_days(rng: RandomNumberGenerator, season: String) -> void:
	var n := 1 + int(rng.randf() < 0.15)
	var drift := 200.0 + rng.randf_range(-40.0, 40.0)
	# The signs, a day ahead: the air turns humid and hazy, the cumulus grows taller through the
	# afternoon (a fair day's at most a light shower), a high veil of old anvils drifts over.
	var first := ceili((_end + 12.0) / 24.0)   # (its 06:00 at least 18 hours off)
	_wind = [drift, 0.6]
	# From that evening the sky thickens: a broken grey deck through the night, opening a little at dawn.
	var dawn := float(first) * 24.0 + 6.0
	var thicken := dawn - rng.randf_range(9.0, 15.0)
	_add(thicken - _end, "clear", 0.15, 0.6, 0.05, 0.45, "humid")
	_add(dawn - _end, "cloudy", 0.6, 0.4, 0.5, 0.6, "thickening")
	for i in n:
		# A storm day: turreted mid-level cloud at dawn (altocumulus castellanus, the classic sign),
		# cumulus building steadily from the morning on, a broken, towering sky by early afternoon,
		# and the storm only out of that, between 14:00 and 18:30.
		var day := floori(_end / 24.0 + 0.01)
		var cloudy := float(day) * 24.0 + rng.randf_range(8.0, 9.5)
		var build := cloudy + rng.randf_range(4.0, 6.0)
		_wind = [drift, 0.6]
		_add(cloudy - _end, "clear", 0.3, 0.2, 0.6, 0.3, "sultry")
		_wind = [drift, 0.8]
		_add(build - _end, "cloudy", 0.2, 0.3, 0.3, 0.4, "storm day")
		_wind = [drift, 0.9]
		_add(rng.randf_range(2.0, 3.0), "gathering", 0.2, 0.3, 0.3, 0.6, "storm day")
		_wind = [drift + rng.randf_range(-60.0, 60.0), 1.8]   # the storm's own gusts
		_add(rng.randf_range(1.0, 2.0), "storm" if rng.randf() < 0.9 else "hail", 0.6, 1.0, 0.6, 0.6, "storm day")
		_last_storm = _end
		_wind = [drift, 1.0]
		_add(rng.randf_range(0.5, 1.5), "rain", 1.0, 1.0, 0.5, 0.4, "storm day")
		_wind = [drift, 0.6]
		_add(rng.randf_range(1.5, 3.0), "cloudy", 1.0, 0.8, 0.4, 0.2, "anvil")
		# The evening clears, the anvil's cirrus drifting away overnight.
		var morning := floori(_end / 24.0 + 1.0) * 24.0 + 6.0
		_add(morning - _end, "clear", 0.8, 0.2, 0.2, 0.0, "after storm")
	if rng.randf() < 0.3:
		# The breakdown: a cold front through the next afternoon, out of a grey, heaped sky.
		_wind = [230.0 + rng.randf_range(-20.0, 20.0), 1.0]
		_add(rng.randf_range(3.0, 5.0), "clear", 0.5, 0.6, 0.3, 0.5, "unsettled")
		_add(rng.randf_range(4.5, 6.5), "cloudy", 0.5, 0.4, 0.5, 0.5, "prefrontal")
		_wind = [250.0 + rng.randf_range(-20.0, 20.0), 1.3]
		_add(rng.randf_range(2.0, 3.0), "gathering", 0.3, 0.3, 0.4, 0.4, "cold front")
		_wind = [270.0 + rng.randf_range(-15.0, 15.0), 1.8]
		var hours := rng.randf_range(1.0, 2.0)
		var burst := "storm" if rng.randf() < 0.25 else "rain"
		_add(_burst(hours, burst), burst, 0.3, 0.2, 0.3, 0.1, "cold front")
		_wind = [300.0 + rng.randf_range(-20.0, 20.0), 1.5]
		_add(rng.randf_range(2.0, 4.0), "windy", 0.1, 0.0, 0.1, 0.0, "fresh")


## For the lab: the forecast's weather over many seasons, as per-season shares of hours and days.
func simulate(days: int) -> String:
	var lines: Array[String] = []
	var stats := {}
	for d in days:
		var season := _season(d)
		var st: Dictionary = stats.get(season, {"days": 0, "hours": {}, "wet_days": 0, "storm_days": 0, "fog_days": 0, "cirrus": 0.0, "alto": 0.0, "types": {}})
		st.days += 1
		var wet := false
		var storm := false
		var fog := false
		for q in 24 * 4:
			var w := at(float(d) * 24.0 + float(q) / 4.0)
			var k: String = w.kind
			st.hours[k] = float(st.hours.get(k, 0.0)) + 0.25
			st.cirrus += float(w.cirrus) / 96.0
			st.alto += float(w.alto) / 96.0
			if k in WET: wet = true
			if k == "storm": storm = true
			if k in ["fog", "mist"]: fog = true
		st.wet_days += int(wet)
		st.storm_days += int(storm)
		st.fog_days += int(fog)
		var ty := day_type(d)
		st.types[ty] = int(st.types.get(ty, 0)) + 1
		stats[season] = st
	for season: String in ["spring", "summer", "autumn", "winter"]:
		if not stats.has(season): continue
		var st: Dictionary = stats[season]
		var total := float(st.days) * 24.0
		var parts: Array[String] = []
		var wet_hours := 0.0
		for k: String in st.hours:
			parts.append("%s %.1f%%" % [k, 100.0 * float(st.hours[k]) / total])
			if k in WET: wet_hours += float(st.hours[k])
		lines.append("%s: wet hours %.1f%%, wet days %.0f%%, storm days %.0f%%, fog days %.0f%%, cirrus %.2f, alto %.2f" % [season,
			100.0 * wet_hours / total, 100.0 * st.wet_days / st.days, 100.0 * st.storm_days / st.days, 100.0 * st.fog_days / st.days,
			st.cirrus / st.days, st.alto / st.days])
		lines.append("  " + ", ".join(parts))
		lines.append("  day types " + str(st.types))
	return "\n".join(lines)
