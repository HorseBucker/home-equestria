extends Node
## Each pony's life anchor (living_world_runtime.gd _discover): where it was made, against her house's door. Prints
## ANCHOR lines after --wait seconds (default 150), then quits.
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
	var arrival: Variant = game.get("arrival")
	if arrival is Object and (arrival as Object).has_method("skip_to_free_home"): (arrival as Object).call("skip_to_free_home")
	await get_tree().create_timer(float(args[args.find("--wait") + 1]) if args.has("--wait") else 150.0).timeout
	var population: Node = game.get("population")
	var life: Object = population.get("life")
	var state: Dictionary = (life.get("core") as Object).get("state")
	var near := 0; var far := 0; var none := 0
	for pid: String in state.places:
		if not ":anchor:" in pid: continue
		var id := pid.get_slice(":", 2)
		var p: Array = state.places[pid].position
		var at := Vector3(float(p[0]), float(p[1]), float(p[2]))
		var house: Variant = population.call("home_house", id)
		if not house is Node3D: none += 1; print("ANCHOR %s at %s (no house)" % [id, at.round()]); continue
		var d := at.distance_to((house as Node).call("outside"))
		if d < 6.0: near += 1
		else: far += 1; print("ANCHOR %s at %s, %.1f m from her door" % [id, at.round(), d])
	var houses: Array[Vector2] = []
	for h: Node in get_tree().get_nodes_in_group("house_interiors"):
		if h is Node3D: houses.append(Vector2((h as Node3D).global_position.x, (h as Node3D).global_position.z))
	var worst := 0.0
	var outdoor := 0
	for pid: String in state.places:
		if not ":outdoor:" in pid: continue
		outdoor += 1
		var p: Array = state.places[pid].position
		var best := INF
		for h: Vector2 in houses: best = minf(best, h.distance_to(Vector2(float(p[0]), float(p[2]))))
		worst = maxf(worst, best)
	print("ANCHOR %d outdoor spots, the farthest %.1f m from a house; %d of %d ponies in town have their spot" % [outdoor, worst,
		state.places.keys().filter(func(k: String) -> bool: return ":anchor:" in k).size(), state.residents.values().filter(func(r: Dictionary) -> bool: return str(r.region) == "ponyville").size()])
	var live: Dictionary = life.get("actors")
	var with_spot := live.keys().filter(func(k: String) -> bool: return state.places.has("ponyville:anchor:" + k)).size()
	print("ANCHOR live ponies %d, %d of them with their spot" % [live.size(), with_spot])
	var kinds := {}
	for pid: String in state.places: kinds[pid.get_slice(":", 1)] = int(kinds.get(pid.get_slice(":", 1), 0)) + 1
	print("ANCHOR places by kind: %s" % kinds)
	print("ANCHOR %d at their doors, %d away from them, %d with no house" % [near, far, none])
	get_tree().quit()
