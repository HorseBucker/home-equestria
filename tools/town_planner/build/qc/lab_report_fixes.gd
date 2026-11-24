extends Node
## The 2026-11-23 player report, checked in the running game: garden cypresses whose foliage (1.22 m) reaches into a
## house's rooms (CYPRESS lines), Flower Gifts' patches and Anon's Mailbox where mod_spots.gd set them (FLOWER /
## MAILBOX lines, with those mods installed), the placed sounds by their landmarks (SOUND lines), and pictures:
## --shots "x,z,height,tx,tz;..." (eye on the ground + height, looking at the ground at tx,tz) to <out dir>/shot_N.png.
##   --lab res://tools/town_planner/build/qc/lab_report_fixes.gd -- --out <dir> [--shots ...]
const FOLIAGE := 1.22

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
	if args.has("--home"):
		var arrival: Variant = game.get("arrival")
		if arrival is Object and (arrival as Object).has_method("skip_to_free_home"): (arrival as Object).call("skip_to_free_home")
		await get_tree().create_timer(8.0).timeout
		if arrival is Object and (arrival as Object).has_method("grant_home"): print("HOME %s" % [(arrival as Object).call("grant_home", "mayor_mare")])
	await get_tree().create_timer(20.0).timeout
	# ---- cypresses against every house's rooms ----
	var spots := preload("res://world/props/ponyville_kit/kit_spots.gd")
	spots._index()
	var rooms: Array = []     # [house name, world polygon]
	for h: Node in get_tree().get_nodes_in_group("house_interiors"):
		var house := h as Node3D
		if house == null or not "floors" in house: continue
		for rect: Rect2 in house.get("floors"):
			var poly := PackedVector2Array()
			for c: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
				var w := house.to_global(Vector3(c.x, 0.0, c.y))
				poly.append(Vector2(w.x, w.z))
			rooms.append([str(house.name), poly, house.global_position])
	var bad := 0; var checked := 0
	for id: String in spots._by_kind.get("cypress", []):
		var row: Dictionary = spots._by_id[id]
		var p := Vector2(float(row.x), float(row.z))
		for room: Array in rooms:
			if (room[2] as Vector3).distance_to(Vector3(p.x, (room[2] as Vector3).y, p.y)) > 20.0: continue
			checked += 1
			var poly: PackedVector2Array = room[1]
			var inside := Geometry2D.is_point_in_polygon(p, poly)
			var d := INF
			for i in poly.size():
				var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
				d = minf(d, q.distance_to(p))
			if inside or d < FOLIAGE:
				bad += 1
				print("CYPRESS %s at (%.1f, %.1f) %.2f m from the rooms of %s%s" % [id, p.x, p.y, d, room[0], " (inside)" if inside else ""])
	print("CYPRESS %d of %d cypresses near rooms reach into one (density %s, %d rooms)" % [bad, spots._by_kind.get("cypress", []).size(), preload("res://world/towns/ponyville/town_density.gd").current(), rooms.size()])
	# ---- sounds ----
	var scape := get_tree().root.find_child("Soundscape", true, false)
	if scape != null and "_loops" in scape:
		for name: String in scape.get("_loops"):
			var p: Variant = scape.get("_loops")[name]
			if p is Node3D: print("SOUND %s at %s" % [name, (p as Node3D).global_position.round()])
	# ---- mods ----
	await get_tree().create_timer(10.0).timeout
	var mods := get_node_or_null("/root/Mods")
	if mods != null:
		var fg := mods.get_node_or_null("flower_gifts")
		if fg != null:
			var moved := 0; var total := 0
			for c: Node in fg.get_children():
				if str(c.name).begins_with("FlowerPatch"):
					total += 1
					if c.has_meta("overhaul_checked"): moved += 1
			print("FLOWER %d patches, %d checked" % [total, moved])
		var mb := mods.get_node_or_null("mailbox")
		if mb != null:
			var root: Variant = mb.get("_root")
			print("MAILBOX %s" % [(root as Node3D).global_position if root is Node3D else "not placed"])
			var home: Variant = mb.get("_home")
			if root is Node3D and home is Node3D:
				var door: Vector3 = (home as Node3D).call("outside")
				var box := (root as Node3D).global_position
				var side := (box - door); side.y = 0.0
				var eye := box + side.normalized().rotated(Vector3.UP, 1.2) * 5.0 + Vector3.UP * 2.0
				game.get("player").global_position = eye
				await get_tree().create_timer(6.0).timeout
				var cam0 := Camera3D.new(); get_tree().root.add_child(cam0); cam0.fov = 70; cam0.current = true
				cam0.global_position = eye; cam0.look_at((door + box) * 0.5)
				await get_tree().create_timer(3.0).timeout
				get_viewport().get_texture().get_image().save_png(out_dir.path_join("mailbox.png"))
				print("MAILBOX door %s, %.1f m from the door" % [door, Vector2(box.x - door.x, box.z - door.z).length()])
				cam0.queue_free()
	# ---- pictures ----
	if args.has("--shots"):
		var cam := Camera3D.new(); get_tree().root.add_child(cam); cam.fov = 70; cam.current = true
		var n := 0
		for s: String in args[args.find("--shots") + 1].split(";"):
			var v := s.split(",")
			var eye := Vector3(float(v[0]), 0.0, float(v[1])); var at := Vector3(float(v[3]), 0.0, float(v[4]))
			game.get("player").global_position = eye
			await get_tree().create_timer(12.0).timeout
			eye.y = WorldTerrain.instance.height_at(eye) + float(v[2]); at.y = WorldTerrain.instance.height_at(at)
			if not is_finite(eye.y): eye.y = float(v[2])
			if not is_finite(at.y): at.y = eye.y - 2.0
			cam.global_position = eye; cam.look_at(at)
			await get_tree().create_timer(3.0).timeout
			n += 1
			get_viewport().get_texture().get_image().save_png(out_dir.path_join("shot_%d.png" % n))
			print("SHOT %d %s -> %s" % [n, eye, at])
	get_tree().quit()
