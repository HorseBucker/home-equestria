extends SceneTree
## Canterlot, stage 3: the city slab as a scene. Reads tools/town_planner/canterlot/out/platform.json (build_mountain.py)
## and writes res://world/canterlot/platform.scn: the slab's top (grass, for now) and its rock (underside and rim), in
## world metres, with a collision shape. world/canterlot/canterlot_ground.gd puts it in the world.
##   godot --headless --xr-mode off --path <project> --script res://tools/town_planner/canterlot/build_platform.gd

const SRC := "res://tools/town_planner/canterlot/out/platform.json"
const OUT := "res://world/canterlot/platform.scn"
const GRASS := "res://world/terrain/textures_gen/bright_grass.png"
const ROCK := "res://world/terrain/textures_gen/mountain.png"
const ROCK_DETAIL := "res://world/terrain/textures_gen/rock_face.png"


func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SRC))
	var mesh := ArrayMesh.new()
	# tinted to the terrain's city ground beside it (measured in game): untinted it read as a bright foreign plate
	_surface(mesh, data.top, _material(GRASS, 1.0 / 6.0, Color(0.72, 0.76, 0.8)))
	# the show's cool blue-violet rock, a little lifted: an underside is always in shade. The terrain's "mountain"
	# texture, as the cliffs round it are painted (cliff.png is brown: the slabs read as foreign plates)
	_surface(mesh, data.rock, _material(ROCK, 1.0 / 40.0, Color(1, 1, 1), 0.6))
	var root := Node3D.new(); root.name = "CanterlotPlatform"
	var view := MeshInstance3D.new(); view.name = "Slab"; view.mesh = mesh
	root.add_child(view); view.owner = root
	var body := StaticBody3D.new(); body.name = "Ground"
	root.add_child(body); body.owner = root
	var shape := CollisionShape3D.new(); shape.name = "Shape"; shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape); shape.owner = root
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	var scene := PackedScene.new(); scene.pack(root)
	var err := ResourceSaver.save(scene, OUT, ResourceSaver.FLAG_COMPRESS)
	print("CANTERLOT_PLATFORM ", OUT, " surfaces ", mesh.get_surface_count(), " aabb ", mesh.get_aabb(), " save ", err)
	quit()


func _surface(mesh: ArrayMesh, part: Dictionary, material: Material) -> void:
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var vs: Array = part.vertices; var ns: Array = part.normals
	for i in range(0, vs.size(), 3):
		v.append(Vector3(vs[i], vs[i + 1], vs[i + 2])); n.append(Vector3(ns[i], ns[i + 1], ns[i + 2]))
	# Godot's front faces wind clockwise seen from outside: the source winds them counter-clockwise
	var idx := PackedInt32Array(); var src: Array = part.indices
	for i in range(0, src.size(), 3):
		idx.append(int(src[i])); idx.append(int(src[i + 2])); idx.append(int(src[i + 1]))
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v; arrays[Mesh.ARRAY_NORMAL] = n; arrays[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _material(texture: String, scale: float, tint: Color, lift := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(texture)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_BACK
	if lift > 0.0:
		m.emission_enabled = true
		m.emission = Color(0.49, 0.50, 0.65) * lift
	return m
