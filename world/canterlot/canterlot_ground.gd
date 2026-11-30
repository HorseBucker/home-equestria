extends RefCounted
## Canterlot remake (tools/town_planner/canterlot): the city's stone, in world metres (platform.scn, built by
## tools/town_planner/canterlot/build_blockout.gd from blockout.py). The terrain is the mountain and the city's ground
## on it; this is everything pony-made that it cannot be: the castle's bowl and the city's edges out over the drop, the
## basins and their pools, the amphitheater, the viewing balcony, the harbor's hubs and causeways, the walls, gates,
## towers, bridges and stairs, and the water (rivers, pools, falls). town_root.gd attaches it beside the town, once.

const SCENE := "res://world/canterlot/platform.scn"


static func attach(town: Node) -> void:
	if not ResourceLoader.exists(SCENE): return
	var parent := town.get_parent()
	if parent == null or parent.get_node_or_null("CanterlotPlatform") != null: return
	var city: Node3D = (load(SCENE) as PackedScene).instantiate()
	city.name = "CanterlotPlatform"
	parent.add_child.call_deferred(city)
