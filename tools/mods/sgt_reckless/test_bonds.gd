extends SceneTree
## Calls the extension's knowledge_line for Reckless and for another pony, outside a world.
func _init() -> void:
	var script := load("res://mods/sgt_reckless/ext/player_bonds.gd") as Script
	var bonds: Node = script.new()
	for id in ["sgt_reckless", "lyra_heartstrings"]:
		print("== ", id, "\n", bonds.call("knowledge_line", id))
	bonds.free()
	quit()
