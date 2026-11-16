extends SceneTree
## Build step 4: the background houses, one scene per design (world/towns/ponyville/background/house_X_bg.scn).
## A background house is the real house seen from outside and nothing more: nopony lives in it or goes in.
## - its outside (walls, roof, door, window frames) merged into one mesh, one surface per material, with
##   identical materials shared: a handful of draws instead of a hundred nodes (the designs' own far
##   versions are kept);
## - the windows opaque: soft lilac panes, as the show draws house windows, instead of clear glass onto an
##   empty room; each pane a little larger than the real one, so it reaches in behind its frame all round
##   (the real panes stop short of the frame and showed slits of daylight), and the inside of the outer walls
##   and roof kept as a plain lilac lining, so anything that still shows past a pane is a wall, not the sky;
##   the front door shut for good;
## - no rooms (floors, room faces, light seals) and no interior script, so it is never in the
##   house_interiors group: residents, beds, furniture and the player's home grant all pass it by;
## - collision: a box over each of its floor rectangles (layout.json), walls high;
## - a small script (background/background_house.gd) that leans what is drawn by the house's own `lean`.
##   godot --headless --xr-mode off --path <project> --script res://tools/town_planner/build/make_background_houses.gd

const OUT := "res://world/towns/ponyville/background"
const SCENES := {"a": "house_a.tscn", "b": "house_b.tscn", "c": "house_c.tscn", "d": "house_d.tscn",
	"e": "house_e.scn", "f": "house_f.scn", "g": "house_g.scn", "h": "house_h.scn"}
## Parts of a house that belong to its rooms (never seen through opaque windows and a shut door).
const INSIDE := ["RoomFace", "FloorSlab", "LightSeal", "WallFill", "EdgeFill", "Baseboard", "FittedFloor", "Interior", "InnerThreshold", "WallBase"]
const PANE_GROW := 1.18        # each window pane, about its own middle
const WALL_HEIGHT := 0.55      # model units: the collision boxes' height (a house is about 1 unit tall)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/towns/ponyville/layout.json"))
	var pane := StandardMaterial3D.new()
	pane.resource_name = "Background window (opaque lilac)"
	pane.albedo_color = Color(0.83, 0.74, 0.93)
	pane.roughness = 0.35
	pane.metallic_specular = 0.6
	var lining := StandardMaterial3D.new()
	lining.resource_name = "Background house lining (opaque lilac)"
	lining.albedo_color = Color(0.72, 0.63, 0.84)
	lining.roughness = 1.0
	# the lining is the outer walls' own mesh again: only its inward faces are drawn (drawn two-sided it lies on
	# the walls themselves and the whole house turns lilac)
	lining.cull_mode = BaseMaterial3D.CULL_FRONT
	var only := OS.get_cmdline_user_args()
	for key: String in SCENES:
		if not only.is_empty() and not only.has(key): continue
		var started := Time.get_ticks_msec()
		var house: Node3D = (load("res://world/towns/ponyville/" + SCENES[key]) as PackedScene).instantiate()
		var tools := {}                 # material -> SurfaceTool
		var order: Array = []
		var source_tris := 0
		var far: Node3D = house.find_child("ExtremelyDistant", true, false) as Node3D
		var range_end := 0.0
		for mi: MeshInstance3D in house.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not _visible(mi, house): continue
			if far != null and far.is_ancestor_of(mi): continue
			var n := str(mi.name)
			var skip := false
			var is_lining := n == "ExteriorRoomFace"          # the inside face of the outer walls and roof
			for word in INSIDE:
				if word in n and not is_lining: skip = true
			var p: Node = mi.get_parent()
			while p != house and p != null:
				if str(p.name) == "HouseInterior": skip = true
				p = p.get_parent()
			if skip: continue
			range_end = maxf(range_end, mi.visibility_range_end)
			var xf := _to_house(mi, house)
			if "Glass" in n:
				var middle := mi.mesh.get_aabb().get_center()
				xf = xf * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * PANE_GROW), middle - middle * PANE_GROW)
			for s in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(s)
				if "Glass" in n: mat = pane
				if is_lining: mat = lining
				mat = _shared(mat)
				if not tools.has(mat):
					var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); st.set_material(mat)
					tools[mat] = st; order.append(mat)
				(tools[mat] as SurfaceTool).append_from(mi.mesh, s, xf)
				source_tris += maxi(mi.mesh.surface_get_array_index_len(s), mi.mesh.surface_get_array_len(s)) / 3
		print("  %s: gathered parts in %.1f s" % [key, (Time.get_ticks_msec() - started) / 1000.0])
		var merged_at := Time.get_ticks_msec()
		var importer := ImporterMesh.new()
		for mat in order:
			var st: SurfaceTool = tools[mat]
			importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, mat)
		var lod_at := Time.get_ticks_msec()
		var mesh := importer.get_mesh()
		var out := Node3D.new(); out.name = "BackgroundHouse" + key.to_upper()
		out.set_script(load("res://world/towns/ponyville/background/background_house.gd"))     # its lean (build_town.py sets each house's)
		out.set_meta("background_house", true)
		out.set_meta("building_design", key)
		var body := MeshInstance3D.new(); body.name = "Exterior"; body.mesh = mesh
		if range_end > 0.0: body.visibility_range_end = range_end
		out.add_child(body); body.owner = out
		if far != null:
			var far_copy := far.duplicate() as Node3D
			out.add_child(far_copy); far_copy.owner = out
			for c in far_copy.find_children("*", "", true, false): c.owner = out
		var col := StaticBody3D.new(); col.name = "Walls"
		out.add_child(col); col.owner = out
		var rects: Array = layout.models[key].get("floor_rectangles", [])
		for i in rects.size():
			var r: Array = rects[i]
			var shape := CollisionShape3D.new(); shape.name = "Wall%d" % i
			var box := BoxShape3D.new(); box.size = Vector3(float(r[2]) - float(r[0]), WALL_HEIGHT, float(r[3]) - float(r[1]))
			shape.shape = box
			shape.position = Vector3((float(r[0]) + float(r[2])) / 2.0, WALL_HEIGHT / 2.0, (float(r[1]) + float(r[3])) / 2.0)
			col.add_child(shape); shape.owner = out
		var packed := PackedScene.new()
		var err := packed.pack(out)
		if err == OK: err = ResourceSaver.save(packed, OUT + "/house_%s_bg.scn" % key, ResourceSaver.FLAG_COMPRESS)
		var tris := 0
		for s in mesh.get_surface_count(): tris += mesh.surface_get_array_index_len(s) / 3
		print("  times: merge %.1f s, lods %.1f s" % [(merged_at - started) / 1000.0, (lod_at - merged_at) / 1000.0])
		print("BG ", key, ": ", order.size(), " surfaces, ", tris, " triangles (from ", source_tris, "), far copy ", far != null, ", walls ", rects.size(), ", save ", err)
		house.free()
		out.free()
	quit()


var _by_signature := {}


## One material for every copy with the same settings (textures and shaders by identity), as
## window_batcher.gd matches them.
func _shared(material: Material) -> Material:
	if material == null: return null
	var parts: Array[String] = [material.get_class()]
	for property in material.get_property_list():
		if not (int(property.usage) & PROPERTY_USAGE_STORAGE): continue
		if str(property.name) in ["resource_name", "resource_path", "resource_local_to_scene", "resource_scene_unique_id"]: continue
		var value: Variant = material.get(property.name)
		parts.append(str(property.name) + "=" + (str(value.get_instance_id()) if value is Object else var_to_str(value)))
	var key := "|".join(parts)
	if not _by_signature.has(key): _by_signature[key] = material
	return _by_signature[key]


## A node's transform relative to the house root, from its parents' own transforms (the scene is not in a tree).
func _to_house(node: Node3D, house: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != house:
		if n is Node3D: xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _visible(node: Node, house: Node) -> bool:
	var n := node
	while n != null and n != house:
		if n is Node3D and not (n as Node3D).visible: return false
		n = n.get_parent()
	return true
