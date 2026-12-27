extends Node
## Ponies know the weather (Better Clouds, Settings: Ponies know the weather; only with Realistic
## weather). The game tells a pony the weather she sees now and nothing else, so a chat could
## grumble about a drought just after a sunshower. Realistic weather's forecast knows every hour, past
## and ahead, so one short lorebook entry (world_context.set_lore) says what the weather has been and
## what the weather team's schedule at Town Hall says is coming, the days summed up as the board in
## the hall shows them (weather_chart.gd _day). The game adds it to a pony's prompt only when the talk
## touches the weather (TRIGGERS), and it reads as background: bring it up only if it comes up.
## Rewritten when the words change (about each game hour at most); taken out whenever this or
## Realistic weather is off, or the forecast stands aside for a weather pinned elsewhere.

const ID := "better_clouds_weather"
const TRIGGERS := ["weather", "rain", "rained", "raining", "rainy", "storm", "storms", "stormy", "thunder",
	"thunderstorm", "lightning", "drought", "dry", "sunny", "sunshine", "shower", "showers", "sunshower",
	"cloud", "clouds", "cloudy", "forecast", "schedule", "wet", "snow", "snowing", "hail", "fog", "foggy",
	"mist", "misty", "wind", "windy", "sky", "umbrella", "puddle", "puddles",
	"plant", "plants", "garden", "water", "watering", "crops",
	# Ponies who keep up with the weather: Dash and the weather team, the mayor, the balloon pilot,
	# and the farmers and flower sellers. Any chat with one of them in it gets the entry.
	"blue_fast", "sunshower_raindrops", "cloud_kicker", "cloudchaser", "flitter", "thunderlane",
	"mayor_mare", "cherry_berry", "golden_harvest", "applesack", "roseluck", "daisy",
	"lily_valley"]
const WET := ["rain", "downpour", "drizzle", "storm", "snow", "blizzard", "hail", "sunshower"]
## How far back to look for the last wet weather (game hours).
const LOOK_BACK := 24.0 * 7.0
const EVERY := 2.0   # real seconds between checks

var mod: Node
var _left := 0.0
var _context: Node   # the world's context the entry was last written to
var _written := ""   # its text there ("" none)


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0: return
	_left = EVERY
	var game: Variant = Mods.game
	var wc: Variant = game.get("world_context") if game is Node and is_instance_valid(game) else null
	if not wc is Node or not is_instance_valid(wc) or not (wc as Node).has_method("set_lore"):
		_context = null
		_written = ""
		return
	if wc != _context:
		_context = wc
		_written = ""
	if not _active():
		withdraw()
		return
	var text := describe(mod.call("_clock", get_node(^"/root/TimeOfDay")))
	if text == _written: return
	var entry := {"id": ID, "text": text, "triggers": TRIGGERS, "viewers": [], "scope": "authored", "priority": 5}
	if bool(_context.call("set_lore", entry)): _written = text


## Takes the entry out of the world now (switched off), if it is there.
func withdraw() -> void:
	_written = ""
	if not is_instance_valid(_context): return
	var lore: Variant = _context.get("lore")
	if lore is Dictionary and (lore as Dictionary).has(ID): _context.call("remove_lore", ID)


func _active() -> bool:
	return mod != null and bool(mod.get("weather_talk")) and bool(mod.get("realistic_weather")) \
		and bool(mod.get("_fc_ready")) and not bool(mod.get("_fc_aside")) and mod.get("_fc") != null \
		and is_instance_valid(mod.get("_chart")) and get_node_or_null(^"/root/TimeOfDay") != null


## The entry's words at game hour t.
func describe(t: float) -> String:
	var fc: RefCounted = mod.get("_fc")
	var chart: Node = mod.get("_chart")
	var day := floori(t / 24.0)
	var h := t - float(day) * 24.0
	var today: Dictionary = chart.call("_day", fc, day)
	var parts: PackedStringArray = []
	parts.append(_last_wet(fc, t, day))
	var now := str((today.hours as Array)[clampi(floori(h * 2.0), 0, 47)])
	var night := h < 6.0 or h >= 20.0
	parts.append("now " + _name(now, night))
	if h < 21.0:
		var later := ""
		var at := -1.0
		for i in range(floori(h * 2.0) + 1, 48):
			var k := str((today.hours as Array)[i])
			if k in WET:
				later = k
				at = float(i) * 0.5
				break
		parts.append("rest of today dry" if later == "" else "%s later today from about %s" % [_name(later, false), _clock(at)])
	parts.append("tomorrow " + _day_words(chart.call("_day", fc, day + 1)))
	parts.append("the day after, " + _day_words(chart.call("_day", fc, day + 2)))
	return "Ponyville weather (the weather team's schedule at Town Hall; background knowledge: mention it only if the weather comes up, and never contradict it): " + "; ".join(parts) + "."


## The last wet weather before t, in words.
func _last_wet(fc: RefCounted, t: float, day: int) -> String:
	var at := floorf(t * 2.0) / 2.0
	var back := 0.0
	while back <= LOOK_BACK:
		var w: Dictionary = fc.call("at", at - back - 0.25)
		var k := str(w.get("shown", w.kind))
		if k in WET:
			var when := at - back - 0.25
			var d := floori(when / 24.0)
			var part := _part(when - float(d) * 24.0)
			var label := _name(k, false)
			if back < 1.0: return label + " just now"
			if d == day: return "%s %s" % [label, "overnight" if part == "night" else "earlier today (%s)" % part]
			if d == day - 1: return "%s %s" % [label, "early yesterday" if part == "night" else "yesterday " + part]
			return "last rain or snow %d days ago (%s)" % [day - d, label]
		back += 0.5
	return "no rain or snow for over a week"


static func _part(h: float) -> String:
	if h < 5.0: return "night"
	if h < 12.0: return "morning"
	if h < 17.0: return "afternoon"
	if h < 21.0: return "evening"
	return "at night"


## A day as the board in the hall sums it up.
static func _day_words(d: Dictionary) -> String:
	var kind := str(d.get("kind", "clear"))
	var words := _name(kind, false)
	if kind in WET and float(d.get("from", -1.0)) >= 0.0: words += " from about " + _clock(float(d.from))
	return words


static func _name(kind: String, night: bool) -> String:
	if night and kind in ["clear", "partly"]: return "a clear night"
	return str({"clear": "sunshine", "partly": "sun and clouds", "windy": "windy", "mist": "morning mist", "fog": "morning fog",
		"cloudy": "cloudy", "gathering": "clouding over", "sunshower": "sunny showers", "drizzle": "light rain", "rain": "rain", "downpour": "heavy rain",
		"hail": "hail", "snow": "snow", "storm": "a thunderstorm", "blizzard": "a blizzard"}.get(kind, kind))


static func _clock(h: float) -> String:
	var hour := floori(fposmod(h, 24.0) + 0.25) % 24
	return "%d %s" % [12 if hour % 12 == 0 else hour % 12, "am" if hour < 12 else "pm"]
