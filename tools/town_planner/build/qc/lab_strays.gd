extends Node
## Ponies out of town: --ids a,b,c (default: everypony) after --wait seconds (default 240): where each stands, what she
## is doing, how far she is from the nearest house. STRAY lines; quits.
func _ready() -> void:
	_go.call_deferred()

func _go() -> void:
	var game: Node
	for i in 2400:
		var scene := get_tree().current_scene
		game = scene if scene != null and "player" in scene else null
		if is_instance_valid(game) and is_instance_valid(game.get("player")) and is_instance_valid(WorldTerrain.instance): break
		await get_tree().create_timer(0.25).timeout
	var args := OS.get_cmdline_user_args()
	var wait := float(args[args.find("--wait") + 1]) if args.has("--wait") else 240.0
	var population: Node = game.get("population")
	var life: Object = population.get("life")
	var state: Dictionary = (life.get("core") as Object).get("state")
	var ids: Array = args[args.find("--ids") + 1].split(",") if args.has("--ids") else state.residents.keys()
	for round_n in 2:
		await get_tree().create_timer(wait / 2.0).timeout
		var houses: Array[Vector2] = []
		for h: Node in get_tree().get_nodes_in_group("house_interiors"):
			if h is Node3D: houses.append(Vector2((h as Node3D).global_position.x, (h as Node3D).global_position.z))
		var out_of_town := 0
		for id: String in ids:
			if not state.residents.has(id): continue
			var r: Dictionary = state.residents[id]
			var entry: Variant = (life.get("actors") as Dictionary).get(id)
			var at: Vector3 = (entry.actor as Node3D).global_position if entry is Dictionary and is_instance_valid(entry.get("actor")) else Vector3(float(r.position[0]), float(r.position[1]), float(r.position[2]))
			var best := INF
			for h: Vector2 in houses: best = minf(best, h.distance_to(Vector2(at.x, at.z)))
			if best > 30.0: out_of_town += 1
			var act: Dictionary = state.activities.get(str(r.activity), {})
			if args.has("--ids") or best > 30.0:
				print("STRAY t%d %s at (%.0f, %.0f), %.0f m from a house: %s %s | %s" % [round_n, id, at.x, at.z, best, act.get("kind", "-"), act.get("place", ""), r.get("last_reason", "")])
		var waiting := 0
		for r: Dictionary in state.residents.values():
			if str(r.region) == "ponyville" and str(r.get("last_reason", "")).begins_with("Waiting"): waiting += 1
		print("STRAY t%d: %d of %d ponies more than 30 m from any house; %d town spots (anchors), %d ponies in town waiting" % [round_n, out_of_town, ids.size(),
			state.places.keys().filter(func(k: String) -> bool: return ":anchor:" in k).size(), waiting])
	get_tree().quit()
