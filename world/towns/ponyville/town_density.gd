extends RefCounted
## Town density (2026-11-17): how many houses Ponyville has, for weaker PCs. Settings > Graphics > Town density
## (video/town_density: Follow preset, Minimum, Low, Medium, High). High is the full town (town.tscn, 260
## houses); the lower settings are their own plans built beside it (tools/town_planner/build/build_density.py:
## town_<setting>.tscn, 75 / 130 / 190 houses), with the same streets, landmarks and lived-in homes.
##
## The town is a different scene at each setting, so a change applies when the world next loads (game.gd
## instances the chosen one; the title screen loads it alongside main.tscn). A house has one name at every
## setting (a pony's garden finds her house by it).
##
## The player's home is kept at every setting: each world's home is remembered here (user://town_homes.json,
## arrival_story.gd), and when the town is instanced every remembered home that this setting does not have as a
## real home is put back where it stood, the background houses under it taken out (keep_homes). Homes from
## before this setting existed are found once from each world's saved state (house:x:y:z) against
## density/houses.json, every house that is a real home at any setting.

const SETTINGS := ["minimum", "low", "medium", "high"]
const LABELS := {"minimum": "Minimum", "low": "Low", "medium": "Medium", "high": "High"}
const HIGH_SCENE := "res://world/towns/ponyville/town.tscn"
const HOUSES := "res://world/towns/ponyville/density/houses.json"
const HOMES := "user://town_homes.json"
const WORLDS := "user://worlds"
## The setting the loaded town was built at ("" before a town is instanced by instance_town).
static var active := ""
## Names of the homes keep_homes put back into the loaded town.
static var restored: Array[String] = []
static var _kit_cache: Dictionary = {}


## The setting the player chose, "Follow preset" resolved through the quality preset (quality.gd town_density).
static func chosen() -> String:
	var value := "preset"
	var tree := Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	if settings != null: value = str(settings.call("get_value", "video/town_density"))
	if value == "preset":
		var quality: Node = tree.root.get_node_or_null("Quality") if tree != null else null
		value = str(quality.call("get_value", "town_density", "high")) if quality != null else "high"
	return value if value in SETTINGS else "high"


## The setting of the town that is loaded, else of the one that would be.
static func current() -> String:
	return active if active != "" else chosen()


static func scene_path(setting: String) -> String:
	if setting == "high": return HIGH_SCENE
	var path := "res://world/towns/ponyville/town_%s.tscn" % setting
	return path if ResourceLoader.exists(path) else HIGH_SCENE


## The chosen town under `zones` as PonyvilleTown, with the remembered homes in it (game.gd, before anything
## else touches the town). Uses the title screen's threaded load of the same scene when there is one.
static func instance_town(zones: Node) -> Node3D:
	var setting := chosen()
	var path := scene_path(setting)
	if path == HIGH_SCENE: setting = "high"
	var packed: PackedScene = null
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
		packed = ResourceLoader.load_threaded_get(path) as PackedScene
	if packed == null: packed = load(path) as PackedScene
	if packed == null and path != HIGH_SCENE:
		setting = "high"; packed = load(HIGH_SCENE) as PackedScene
	active = setting
	_kit_cache.clear()
	var town := packed.instantiate() as Node3D
	town.name = "PonyvilleTown"
	keep_homes(town)
	zones.add_child(town)
	print("[town] density %s: %d houses (%s)" % [setting, _houses(town).size(), path.get_file()])
	return town


# ---- the player's home at every setting ----

static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path): return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


static func _homes_doc() -> Dictionary:
	var doc: Variant = _read_json(HOMES)
	if not doc is Dictionary: doc = {}
	if not (doc as Dictionary).get("worlds") is Dictionary: doc["worlds"] = {}
	if not (doc as Dictionary).get("scanned") is Dictionary: doc["scanned"] = {}
	return doc


static func _write_homes(doc: Dictionary) -> void:
	var file := FileAccess.open(HOMES, FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(doc, "\t"))


## A house node's home record: its scene and where it stands in the town.
static func _record(house: Node3D) -> Dictionary:
	return {"name": str(house.name), "design": str(house.get_meta("building_design", "")), "scene": house.scene_file_path,
		"transform": var_to_str(house.transform)}


## arrival_story.gd, whenever the world's home is found in the town (every load, and at a grant).
static func remember_home(world_dir: String, interior: Node3D) -> void:
	if world_dir.is_empty() or not is_instance_valid(interior): return
	var house := interior.get_parent() as Node3D
	if house == null or not str(house.name).begins_with("plot_") or house.scene_file_path.is_empty(): return
	if house.get_parent() == null or str(house.get_parent().name) != "PonyvilleTown": return
	var doc := _homes_doc()
	var row := _record(house)
	if doc.worlds.get(world_dir) == row: return
	doc.worlds[world_dir] = row
	_write_homes(doc)


## Every world's remembered home: worlds that are gone are forgotten, and a world never seen here yet is read once
## (its saved home's place id matched to a house that is a real home at some setting).
static func _homes() -> Array:
	var doc := _homes_doc()
	var changed := false
	for world: String in (doc.worlds as Dictionary).keys():
		if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(world)):
			doc.worlds.erase(world); changed = true
	var dir := DirAccess.open(WORLDS)
	if dir != null:
		for name: String in dir.get_directories():
			var world := WORLDS.path_join(name)
			if doc.worlds.has(world): continue
			var context := world.path_join("context.json")
			if not FileAccess.file_exists(context): continue
			var stamp := str(FileAccess.get_modified_time(context))
			if str(doc.scanned.get(world, "")) == stamp: continue
			doc.scanned[world] = stamp; changed = true
			var row := _from_saved(context)
			if not row.is_empty(): doc.worlds[world] = row
	if changed: _write_homes(doc)
	return (doc.worlds as Dictionary).values()


## The home a world's saved state names (arrival.home, "house:x:y:z" in tenths of a metre), as a house record.
static func _from_saved(context_path: String) -> Dictionary:
	var place := _saved_home(context_path)
	if place.is_empty(): return {}
	var parts := place.split(":")
	if parts.size() != 4 or parts[0] != "house": return {}
	var at := Vector3(float(parts[1]), float(parts[2]), float(parts[3])) / 10.0
	var data: Variant = _read_json(HOUSES)
	if not data is Dictionary: return {}
	var best := {}
	var best_d := 0.6
	for name: String in (data as Dictionary).get("houses", {}):
		var row: Dictionary = data.houses[name]
		var t := _row_transform(row.transform)
		var d := Vector2(t.origin.x - at.x, t.origin.z - at.z).length()     # (the ground's height is the build's)
		if d < best_d: best_d = d; best = {"name": name, "design": str(row.design), "scene": str(row.scene), "transform": var_to_str(t)}
	return best


static func _saved_home(context_path: String) -> String:
	var doc: Variant = _read_json(context_path)
	if not doc is Dictionary: return ""
	var state: Variant = (doc as Dictionary).get("state", doc)
	if not state is Dictionary: return ""
	var arrival: Variant = (state as Dictionary).get("arrival")
	return str((arrival as Dictionary).get("home", "")) if arrival is Dictionary else ""


## houses.json writes a transform as the scene file does: the basis by rows, then the origin.
static func _row_transform(v: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(v[0], v[3], v[6]), Vector3(v[1], v[4], v[7]), Vector3(v[2], v[5], v[8])), Vector3(v[9], v[10], v[11]))


## The town's houses: real homes (plot_*) and background houses (bg_*), with their design.
static func _houses(town: Node) -> Array:
	var out: Array = []
	var holder := town.get_node_or_null("BackgroundHouses")
	for parent: Node in [town, holder]:
		if parent == null: continue
		for child: Node in parent.get_children():
			var name := str(child.name)
			if not child is Node3D or not (name.begins_with("plot_") or name.begins_with("bg_")): continue
			var design := str(child.get_meta("building_design", ""))
			if design.is_empty():
				var m := RegEx.create_from_string("house_(\\w)(_bg)?\\.").search(child.scene_file_path)
				if m != null: design = m.get_string(1)
			out.append([child, design])
	return out


static var _footprints: Dictionary = {}

## A house's footprint on the ground (x, z), from its design's outline at scale 1 and its transform.
static func _footprint(design: String, t: Transform3D) -> PackedVector2Array:
	if _footprints.is_empty():
		var data: Variant = _read_json(HOUSES)
		if data is Dictionary: _footprints = (data as Dictionary).get("footprints", {})
	var out := PackedVector2Array()
	for p: Array in _footprints.get(design, []):
		var w := t * Vector3(float(p[0]), 0.0, float(p[1]))
		out.append(Vector2(w.x, w.z))
	return out


## Puts every remembered home back into `town` (not yet in the tree) where this setting has no real home at its spot:
## the houses its footprint would stand on are taken out first, never a pony's home or another remembered one.
static func keep_homes(town: Node3D) -> void:
	restored.clear()
	var homes := _homes()
	if homes.is_empty(): return
	var houses := _houses(town)
	var kept_spots: Array[Vector3] = []
	for home: Variant in homes:
		var spot: Variant = str_to_var(str((home as Dictionary).get("transform", ""))) if home is Dictionary else null
		if spot is Transform3D: kept_spots.append((spot as Transform3D).origin)
	for home: Variant in homes:
		if not home is Dictionary: continue
		var t: Variant = str_to_var(str(home.get("transform", "")))
		var scene := str(home.get("scene", ""))
		var design := str(home.get("design", ""))
		if not t is Transform3D or not ResourceLoader.exists(scene): continue
		var at: Vector3 = (t as Transform3D).origin
		var standing := false
		for pair: Array in houses:
			var node: Node3D = pair[0]
			if is_instance_valid(node) and str(node.name).begins_with("plot_") and node.transform.origin.distance_to(at) < 0.3 and pair[1] == design:
				standing = true; break
		if standing: continue
		var mine := _footprint(design, t)
		if mine.size() >= 3:
			var inset := Geometry2D.offset_polygon(mine, -0.1)      # touching is not standing on
			if not inset.is_empty(): mine = inset[0]
		for pair: Array in houses:
			var node: Node3D = pair[0]
			if not is_instance_valid(node) or node.get_parent() == null: continue
			var spot: Transform3D = node.transform if node.get_parent() == town else (node.get_parent() as Node3D).transform * node.transform
			if spot.origin.distance_to(at) > 40.0: continue
			if node.has_meta("reserved_for"): continue        # a pony's home stays
			# another remembered home standing as a real one stays (a background house on a home's spot goes)
			if str(node.name).begins_with("plot_") and kept_spots.any(func(k: Vector3) -> bool: return k.distance_to(spot.origin) < 0.3): continue
			var theirs := _footprint(str(pair[1]), spot)
			if mine.size() < 3 or theirs.size() < 3 or Geometry2D.intersect_polygons(mine, theirs).is_empty(): continue
			node.get_parent().remove_child(node); node.free()
		var house := (load(scene) as PackedScene).instantiate() as Node3D
		var name := str(home.get("name", "plot_home"))
		house.name = name if town.get_node_or_null(name) == null else name + "_home"
		house.transform = t
		house.set_meta("building_design", design)
		house.set_meta("residential_plot", str(house.name))
		house.set_meta("vacant", true)
		town.add_child(house)
		restored.append(str(house.name))
		houses = _houses(town)
		print("[town] kept a home at this density: %s (%s) at %s" % [house.name, design, at])


# ---- the gardens ----

## The kit's rows (placements.json "entries") for the town at `setting`: below high, the full town's gardens (rows
## of group house:*, id *_ovNNNN) give way to that town's own (ponyville_kit/density/<setting>.json).
static func kit_entries(parsed: Dictionary, setting: String = "") -> Array:
	if setting.is_empty(): setting = current()
	var entries: Array = parsed.get("entries", [])
	if setting == "high": return entries
	if _kit_cache.has(setting): return _kit_cache[setting]
	var patch: Variant = _read_json("res://world/props/ponyville_kit/density/%s.json" % setting)
	if not patch is Dictionary: return entries
	var full_garden := RegEx.create_from_string("_ov\\d+$")
	var out: Array = []
	for row: Variant in entries:
		if row is Dictionary and str(row.get("group", "")).begins_with("house:") and full_garden.search(str(row.get("id", ""))) != null: continue
		out.append(row)
	out.append_array((patch as Dictionary).get("entries", []))
	_kit_cache[setting] = out
	return out


# ---- the settings row ----

## The note when the setting changes (settings.gd): when it applies, and any world whose home could not be found
## (it would be lost at a setting without it).
static func change_note() -> String:
	var setting := chosen()
	var text := "Town density %s: " % LABELS[setting]
	if active != "" and setting == active: return text + "as the town is now."
	text += "from the next time a world loads (in a world: Reload world now). Your home stays yours at every density."
	var lost := homes_at_risk()
	if not lost.is_empty():
		text += " Warning: the home in %s could not be found, so at this density it would be lost and you would need a new one." % ", ".join(lost)
	return text


## Worlds with a saved home in the town that is not remembered (user://town_homes.json could not be written): only
## those could lose it. (A home from before the overhaul is in no town at any setting, and is not counted.)
static func homes_at_risk() -> Array:
	_homes()
	var known := _homes_doc().worlds as Dictionary
	var out: Array = []
	var dir := DirAccess.open(WORLDS)
	if dir == null: return out
	for name: String in dir.get_directories():
		var world := WORLDS.path_join(name)
		if known.has(world): continue
		if not _from_saved(world.path_join("context.json")).is_empty(): out.append("world \"%s\"" % name)
	return out
