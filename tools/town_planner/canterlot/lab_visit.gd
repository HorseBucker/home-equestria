extends Node
## A visit to the Canterlot site in a source run: once the world is in, the player is put in flight mode at a spot
## (default: above the foothills south of the site) facing the site, and the game keeps running.
##   godot --xr-mode off --path . -- --new-game --skip-title --weather clear --lab res://tools/town_planner/canterlot/lab_visit.gd [--at x,y,z] [--face x,z]
## view_site.cmd starts it. In the game: Space up, Ctrl down, Shift faster; \ toggles flying; ` opens the console.
func _ready() -> void:
	_go.call_deferred()

func _go() -> void:
	var game: Node
	for i in 2400:
		var scene := get_tree().current_scene
		game = scene if scene != null and "player" in scene else null
		if is_instance_valid(game) and is_instance_valid(game.get("player")) and is_instance_valid(WorldTerrain.instance): break
		await get_tree().create_timer(0.25).timeout
	if not is_instance_valid(game): return
	var args := OS.get_cmdline_user_args()
	var at := Vector3(560, 260, -900)
	var face := Vector2(880, -2300)
	if "--at" in args:
		var a := args[args.find("--at") + 1].split(","); at = Vector3(float(a[0]), float(a[1]), float(a[2]))
	if "--face" in args:
		var f := args[args.find("--face") + 1].split(","); face = Vector2(float(f[0]), float(f[1]))
	var body: Node3D = game.player.get_node_or_null("Body") if game.get("xr_active") else game.player
	if "flying" in body: body.set("flying", true)
	if body.has_method("teleport"): body.call("teleport", at)
	else: body.global_position = at
	if "velocity" in body: body.set("velocity", Vector3.ZERO)
	# forward is -z: turn to face the site
	body.rotation.y = atan2(-(face.x - at.x), -(face.y - at.z))
	print("[canterlot] visit at ", at, " facing ", face)
