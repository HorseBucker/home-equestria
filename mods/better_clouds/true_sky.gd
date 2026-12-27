extends Node
## True Night Sky beside this mod: its six switches for clouds are locked off, on its settings page too, with a note
## saying why. Two paint clouds of their own over these (mother-of-pearl, night-shining); the other four light the
## game's clouds, which aren't there any more (main.gd _patch_true_night). All else in that mod is the player's to choose.
## Its files are never written: what was chosen there comes back when this mod goes.
##
## Its red sprites flash over a storm that has just moved off, but in a direction drawn by chance: here it is told
## the way the wind carried it.
##
## Runs while the game is paused (the Esc menu) and on the title screen: its page is open there, and its
## "Reset to defaults" switches everything on.

const COLOURS := "res://mods/night_sky/colours.gd"
const LOCKED: Array[String] = ["pearl_clouds", "shining_clouds", "sun_rays", "sunlit_clouds", "moonlit_clouds", "iridescent_clouds"]
const NOTE := "Off while Better Clouds is on: that mod handles the clouds."
const WAS := &"better_clouds_was"     # on a locked switch: what its row was before

var mod: Node                 # main.gd
var _colours: GDScript = null
var _pages: Array[Node] = []  # settings pages (main.gd hands them over)
var _left := 0.0
var _released := false


func _init() -> void:
	name = "TrueSky"
	process_mode = Node.PROCESS_MODE_ALWAYS


func add_page(page: Node) -> void:
	if page not in _pages: _pages.append(page)


## Once a second: a storm is noted while it stands here, and when it has gone and that mod has drawn its direction
## (_ns_storm, the seconds it still flashes, has begun), the direction is downwind.
var _storm_here := false
var _storm_gone := false

func _aim_sprites() -> void:
	var weather := get_tree().get_first_node_in_group("weather")
	var here := weather != null and str(weather.get("kind")) == "storm"
	if _storm_here and not here: _storm_gone = true
	_storm_here = here
	if here or not _storm_gone: return
	var sky := get_tree().get_first_node_in_group("sky_controller")
	var flashes: Variant = sky.get("_ns_storm") if sky != null else null
	var drift: Variant = sky.get("_cloud_drift_day") if sky != null else null
	if not (flashes is float) or not (drift is Vector2) or (drift as Vector2).is_zero_approx():
		_storm_gone = false
		return
	if float(flashes) <= 0.0: return   # (not begun yet)
	_storm_gone = false
	# (Its directions are (sin, 0, -cos).)
	sky.set("_ns_storm_way", atan2((drift as Vector2).x, -(drift as Vector2).y))


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0 and not _page_open(): return
	if _left <= 0.0: _aim_sprites()
	_left = 1.0
	if _colours == null:
		if not ResourceLoader.exists(COLOURS): return
		_colours = load(COLOURS) as GDScript
		if _colours == null or not (_colours.get("_on") is Dictionary): _colours = null; return
	# (Its sky could not take these clouds: then its own are up, and so are their switches.)
	if mod.get("_sky_failed") == true:
		release()
		return
	_released = false
	_colours.call("enabled", LOCKED[0])      # (reads its file the first time)
	var on: Dictionary = _colours.get("_on")
	var changed := false
	for effect in LOCKED:
		if on.get(effect, true) == false: continue
		on[effect] = false
		changed = true
	if changed: _colours.call("_redraw_sky")
	for page in _shown():
		if _dress(page) or changed: page.call("_nsc_show")


## Its page is in view: looked at each frame, so that nothing is seen to switch on and off again.
func _page_open() -> bool:
	for page in _shown():
		if page.get("_nsc_open") == true and (page as Control).is_visible_in_tree(): return true
	return false


func _shown() -> Array[Node]:
	var out: Array[Node] = []
	for i in range(_pages.size() - 1, -1, -1):
		if not is_instance_valid(_pages[i]): _pages.remove_at(i)
		elif _pages[i].has_method("_nsc_show") and _pages[i].get("_nsc_rows") is Dictionary: out.append(_pages[i])
	return out


## The locked rows, greyed out with the note in place of their own. True if any was new (the page builds them afresh
## for a new size).
func _dress(page: Node) -> bool:
	var any := false
	var rows: Dictionary = page.get("_nsc_rows")
	for effect in LOCKED:
		var row: Variant = rows.get(effect)
		if not (row is Array) or (row as Array).is_empty() or not is_instance_valid(row[0]) or not (row[0] is CheckButton): continue
		var switch := row[0] as CheckButton
		if switch.has_meta(WAS): continue
		var was := {"focus": switch.focus_mode}
		switch.disabled = true
		switch.focus_mode = Control.FOCUS_NONE
		var line := switch.get_parent()
		var texts: Node = line.get_child(0) if line != null and line.get_child_count() > 0 else null
		if texts != null and texts.get_child_count() > 1 and texts.get_child(0) is Label and texts.get_child(1) is Label:
			was.title = texts.get_child(0)
			was.note = texts.get_child(1)
			was.text = (was.note as Label).text
			(was.title as Label).modulate.a = 0.5
			(was.note as Label).text = NOTE
		switch.modulate.a = 0.4
		switch.set_meta(WAS, was)
		any = true
	return any


## This mod goes (or its clouds aren't in that sky): the switches as the player left them.
func release() -> void:
	if _colours == null: return
	var undressed := false
	for page in _shown():
		for effect in LOCKED:
			var row: Variant = (page.get("_nsc_rows") as Dictionary).get(effect)
			if not (row is Array) or (row as Array).is_empty() or not is_instance_valid(row[0]) or not (row[0] as Node).has_meta(WAS): continue
			var switch := row[0] as CheckButton
			var was: Dictionary = switch.get_meta(WAS)
			switch.disabled = false
			switch.focus_mode = was.focus
			switch.modulate.a = 1.0
			if is_instance_valid(was.get("note")):
				(was.title as Label).modulate.a = 1.0
				(was.note as Label).text = was.text
			switch.remove_meta(WAS)
			undressed = true
	if not undressed and _released: return
	_released = true
	var file := ConfigFile.new()
	file.load(str(_colours.call("path")))
	var on: Dictionary = _colours.get("_on")
	for effect in LOCKED: on[effect] = bool(file.get_value("look", effect, true))
	_colours.call("_redraw_sky")
	for page in _shown(): page.call("_nsc_show")
