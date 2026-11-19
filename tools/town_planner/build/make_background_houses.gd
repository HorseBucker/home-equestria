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
		_dress_doors(house, SCENES[key].get_basename())
		var tools := {}                 # [material, vertex layout] -> SurfaceTool
		var order: Array = []
		var source_tris := 0
		var far: Node3D = house.find_child("ExtremelyDistant", true, false) as Node3D
		var range_end := 0.0
		var backings: Array = []        # [mesh, transform in the house]: kept whole (see _back_door)
		for mi: MeshInstance3D in house.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not _visible(mi, house): continue
			if str(mi.name).begins_with("DoorBacking"):
				backings.append([mi.mesh, _to_house(mi, house)]); continue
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
				# One surface per material AND per kind of vertex (which of normals, tangents, colours, UVs, UV2 it
				# carries): a SurfaceTool takes its vertex layout from the first mesh given to it, and parts of another
				# layout joined to it lose what it lacks. Design h's front door shares the walls' material but not
				# their layout, and came out with the wrong piece of the texture on it (play test 2026-11-16).
				var layout_bits: int = mi.mesh.surface_get_format(s) & (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR
					| Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2 | Mesh.ARRAY_FORMAT_CUSTOM0)
				var slot := [mat, layout_bits]
				if not tools.has(slot):
					var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); st.set_material(mat)
					tools[slot] = st; order.append(slot)
				(tools[slot] as SurfaceTool).append_from(mi.mesh, s, xf)
				source_tris += maxi(mi.mesh.surface_get_array_index_len(s), mi.mesh.surface_get_array_len(s)) / 3
		print("  %s: gathered parts in %.1f s" % [key, (Time.get_ticks_msec() - started) / 1000.0])
		var merged_at := Time.get_ticks_msec()
		var importer := ImporterMesh.new()
		for slot: Array in order:
			var st: SurfaceTool = tools[slot]
			st.index()      # the LOD generator works on indexed surfaces only
			importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, slot[0])
		# Simpler versions for distance, chosen by the renderer as the house gets smaller on screen, as the real
		# houses' imported meshes have (2026-11-17: without them a background house drew more triangles than the
		# real house beside it; perf_lab.gd measured the town's street views up to a quarter heavier).
		importer.generate_lods(60.0, 25.0, [])
		var lods := 0
		for s in importer.get_surface_count(): lods = maxi(lods, importer.get_surface_lod_count(s))
		var lod_at := Time.get_ticks_msec()
		var mesh := importer.get_mesh()
		var out := Node3D.new(); out.name = "BackgroundHouse" + key.to_upper()
		out.set_script(load("res://world/towns/ponyville/background/background_house.gd"))     # its lean (build_town.py sets each house's)
		out.set_meta("background_house", true)
		out.set_meta("building_design", key)
		var body := MeshInstance3D.new(); body.name = "Exterior"; body.mesh = mesh
		if range_end > 0.0: body.visibility_range_end = range_end
		out.add_child(body); body.owner = out
		for i in backings.size():
			var backing := MeshInstance3D.new(); backing.name = "DoorBacking%d" % i
			backing.mesh = backings[i][0]; backing.transform = backings[i][1]
			backing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if range_end > 0.0: backing.visibility_range_end = range_end
			out.add_child(backing); backing.owner = out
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
		print("BG ", key, ": ", order.size(), " surfaces, up to ", lods, " LODs, ", tris, " triangles (from ", source_tris, "), far copy ", far != null, ", walls ", rects.size(), ", save ", err)
		house.free()
		out.free()
	quit()


## A real house's doors are finished when the game runs (hinged_door.gd _ready): the door's artwork, cut out of
## the shell as it was drawn, is swapped for a cleaned panel (door_panels/replacements.json), and an arched door
## is set back into its frame with a jamb lining the gap (ARCH_INSETS, door_frames/). A background house never
## runs that script, so the same is done here before its parts are merged: without it design h showed the raw
## cut-out, a tangle of overlapping wall triangles, where its front door should be (play test 2026-11-16).
func _dress_doors(house: Node3D, scene_name: String) -> void:
	var hinged: Script = load("res://world/buildings/hinged_door.gd")
	var insets: Dictionary = hinged.get_script_constant_map().get("ARCH_INSETS", {})
	var panels: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/buildings/door_panels/replacements.json"))
	for door: Node in house.find_children("*", "AnimatableBody3D", true, false):
		if door.get_script() != hinged: continue
		var leaf := door as Node3D
		var art := leaf.get_node_or_null("OriginalDoorArtwork") as MeshInstance3D
		if art != null and art.mesh != null and panels.has(art.mesh.resource_path):
			for s in art.mesh.get_surface_count(): art.set_surface_override_material(s, null)
			art.material_override = null
			art.mesh = load(panels[art.mesh.resource_path])
		var inset_key := scene_name + ":" + str(leaf.name)
		_back_door(leaf, insets.get(inset_key, 0.0))
		if not insets.has(inset_key): continue
		leaf.position += leaf.transform.basis * Vector3(0, 0, -float(insets[inset_key]))
		var reveal_name := "DoorReveal" if str(leaf.name) == "FrontDoor" else str(leaf.name) + "Reveal"
		var path := "res://world/buildings/door_frames/" + inset_key.replace(":", "_") + ".res"
		var parent := leaf.get_parent() as Node3D
		if parent == null or not ResourceLoader.exists(path): continue
		var jamb := MeshInstance3D.new(); jamb.name = reveal_name + "Inset"; jamb.mesh = load(path)
		var reveal := parent.get_node_or_null(reveal_name) as MeshInstance3D
		if reveal != null and reveal.mesh != null:
			jamb.material_override = reveal.get_active_material(0)
			jamb.visibility_range_end = reveal.visibility_range_end
		parent.add_child(jamb)
		print("  ", scene_name, ": ", leaf.name, " set back ", insets[inset_key], ", jamb ", path.get_file())


## A real house has a floor and a room behind its front door; a background house has neither, so wherever the
## door does not quite fill its opening (the cleaned panels leave slivers, and an arched leaf set back into its
## frame leaves a gap round its top and foot) one looked through the house onto the grass under it (play test
## 2026-11-17: "Background G and E homes ... allowing you to see through it"). A dark board fills the opening
## just behind the leaf, as the dim hall behind a real door would.
var _backing_material: StandardMaterial3D
func _back_door(leaf: Node3D, inset: float) -> void:
	var parent := leaf.get_parent() as Node3D
	var reveal_name := "DoorReveal" if str(leaf.name) == "FrontDoor" else str(leaf.name) + "Reveal"
	var reveal := parent.get_node_or_null(reveal_name) as MeshInstance3D if parent != null else null
	if reveal == null or reveal.mesh == null: return
	var box: AABB = reveal.transform * reveal.mesh.get_aabb()
	if _backing_material == null:
		_backing_material = StandardMaterial3D.new()
		_backing_material.resource_name = "Background door backing (dim hall)"
		_backing_material.albedo_color = Color(0.11, 0.085, 0.1)
		_backing_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_backing_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# A deep closed dish (2026-11-18 play test, round 8: "The black background needs to be more like a rectangular
	# dish bowl that goes around the door and connects to the doorframe, leaving no gaps to see through, and it needs
	# to be solid"): back, floor, top and both sides, from just behind the leaf (once set back) forward to the face
	# of the door's frame, a little wider and taller than the opening, so its rim is hidden in the wall and frame all
	# the way round; the open front is the doorway. Unlit, so it reads as one dark hall from every side, and drawn as
	# its own part (not merged and simplified with the house: its distance versions lost the thin box's faces). The
	# offsets are in the model's own units, about 11 times smaller than metres.
	var leaf_z: float = leaf.position.z - inset          # the leaf's front once set back
	var back := minf(leaf_z, box.position.z) - 0.012
	var front := box.end.z - 0.0015
	var grow := maxf(0.006, box.size.x * 0.06)
	var bottom := box.position.y - grow
	var top := box.end.y + grow
	var half := box.size.x * 0.5 + grow
	var mid := box.get_center().x
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector3(mid - half, bottom, back), Vector3(mid + half, bottom, back), Vector3(mid + half, top, back), Vector3(mid - half, top, back),
		Vector3(mid - half, bottom, front), Vector3(mid + half, bottom, front), Vector3(mid + half, top, front), Vector3(mid - half, top, front)]
	for face: Array in [[0, 1, 2, 3], [4, 5, 1, 0], [3, 2, 6, 7], [4, 0, 3, 7], [1, 5, 6, 2]]:      # back, floor, top, two sides
		var q: Array = face.map(func(i: int) -> Vector3: return corners[i])
		var n := (Vector3(q[1]) - Vector3(q[0])).cross(Vector3(q[2]) - Vector3(q[0])).normalized()
		for v: Vector3 in [q[0], q[1], q[2], q[0], q[2], q[3]]:
			st.set_normal(n); st.set_uv(Vector2.ZERO); st.add_vertex(v)
	st.set_material(_backing_material)
	var board := MeshInstance3D.new(); board.name = "DoorBacking"; board.mesh = st.commit()
	parent.add_child(board)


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
