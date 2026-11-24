extends Node
## Watch Party before 1.2.1 in the remade town (mod_spots.gd): with its pack in user://mods, the vintage set's spot in
## the world's save and where it is laid out (VINTAGE lines), then, with every set put up for sale at once, where the
## market's television stand and remote counter stand (STAND lines), and pictures of both to <out dir>.
##   --lab res://tools/town_planner/build/qc/lab_watch_party.gd -- --out <dir> [--old]
## --old: the world's save has the vintage set laid out at 1.2.0's old spot (a world from before), and Anon starts by it.
const OLD_FOREST := Vector3(136.26, -22.55, 104.24)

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
	var out_dir := args[args.find("--out") + 1] if args.has("--out") else OS.get_user_data_dir()
	var mods := get_node_or_null("/root/Mods")
	print("WP mod node %s, spots.json %s" % [mods.get_node_or_null("watch_party") != null, FileAccess.file_exists("res://mods/watch_party/spots.json")])
	var player: Node3D = game.get("player")
	await get_tree().create_timer(15.0).timeout
	var data: Dictionary = mods.call("state", "watch_party")
	if args.has("--old"):
		data["spots"] = {"goods:watch-tv-vintage": [OLD_FOREST.x, OLD_FOREST.y, OLD_FOREST.z, deg_to_rad(330.0)]}
		player.global_position = OLD_FOREST + Vector3(10, 3, 10)
		await get_tree().create_timer(4.0).timeout
	print("VINTAGE saved spot %s (first_day %s)" % [(data.get("spots", {}) as Dictionary).get("goods:watch-tv-vintage"), data.get("first_day")])
	player.global_position = Vector3(405.0, 0.0, 66.0)
	player.global_position.y = WorldTerrain.instance.height_at(player.global_position) + 1.0
	await get_tree().create_timer(12.0).timeout
	var find := game.get_node_or_null("WatchPartyFind_watch-tv-vintage") as Node3D
	print("VINTAGE laid out %s, saved spot %s" % [find.global_position if find != null else "no", (data.get("spots", {}) as Dictionary).get("goods:watch-tv-vintage")])
	if find != null:
		await _shot(find.global_position + Vector3(3.0, 1.6, -2.5), find.global_position + Vector3.UP * 0.4, out_dir.path_join("vintage.png"))
	# ---- the market: everything for sale now ----
	data["market_now"] = {"goods:watch-tv-vintage": true, "goods:watch-tv-flat": true, "goods:watch-tv-flat-wall": true, "goods:watch-tv-remote": true}
	var white := Vector3(128.0, -12.0, -296.0)
	player.global_position = white + Vector3(0.0, 1.0, 9.0)
	await get_tree().create_timer(12.0).timeout
	var shop: Node = null
	for node: Node in get_tree().root.find_children("*", "", true, false):
		if node.has_method("_watch_party_place"): shop = node; break
	print("STAND shop world %s" % [shop])
	if shop != null: shop.call("_watch_party_place")
	await get_tree().create_timer(4.0).timeout
	var town := game.get_node_or_null("Zones/PonyvilleTown")
	var pink := town.get_node_or_null("RNLScenery/Town/Market/tent_friagram_pinkish_01") if town != null else null
	var stand: Node3D = null
	if pink != null:
		for c: Node in pink.get_children():
			if str(c.name).contains("ShopDisplay_"):
				var d := c as Node3D
				var goods: Array = []
				for n: Node in d.find_children("Shop_*", "", true, false): goods.append("%s %s" % [n.name, ((n as Node3D).global_position - d.global_position).round()])
				print("STAND %s at %s facing %.0f, moved %s; goods (from it) %s" % [d.name, d.global_position, rad_to_deg(d.global_basis.get_euler().y), d.has_meta("overhaul_spot"), goods])
				if str(d.name).contains("televisions"): stand = d
	if stand != null:
		var front := stand.global_basis.z
		await _shot(stand.global_position + front * 4.0 + Vector3.UP * 1.7, stand.global_position + Vector3.UP * 0.8, out_dir.path_join("stand.png"))
	get_tree().quit()

func _shot(eye: Vector3, at: Vector3, path: String) -> void:
	var cam := Camera3D.new(); get_tree().root.add_child(cam); cam.fov = 70; cam.current = true
	cam.global_position = eye; cam.look_at(at)
	await get_tree().create_timer(3.0).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT %s" % path)
	cam.queue_free()
