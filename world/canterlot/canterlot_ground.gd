extends RefCounted
## Canterlot remake (tools/town_planner/canterlot): the city's ground, a rock slab jutting out of the mountain's side
## over the drop (platform.scn, built by tools/town_planner/canterlot/build_platform.gd). The terrain cannot hang over
## air, so the slab is its own mesh, in world metres. town_root.gd attaches it beside the town, once.

const SCENE := "res://world/canterlot/platform.scn"


static func attach(town: Node) -> void:
	if not ResourceLoader.exists(SCENE): return
	var parent := town.get_parent()
	if parent == null or parent.get_node_or_null("CanterlotPlatform") != null: return
	var slab: Node3D = (load(SCENE) as PackedScene).instantiate()
	slab.name = "CanterlotPlatform"
	parent.add_child.call_deferred(slab)
