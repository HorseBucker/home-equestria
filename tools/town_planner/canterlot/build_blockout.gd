extends SceneTree
## Canterlot's blockout as a scene. Reads tools/town_planner/canterlot/out/blockout.json (blockout.py meshes) and writes
## res://world/canterlot/platform.scn: one mesh per material (grass, stone, trim, steps, roof, water, falls), the
## collision of what is walked on and leant against (stone, grass, trim, the towers, and smooth ramps under the stairs and
## the amphitheater's seats), and the water on world_water.gd's layer. world/canterlot/canterlot_ground.gd puts it in
## the world.
##   godot --headless --xr-mode off --path <project> --script res://tools/town_planner/canterlot/build_blockout.gd

const SRC := "res://tools/town_planner/canterlot/out/blockout.json"
const OUT := "res://world/canterlot/platform.scn"
const GRASS := "res://world/terrain/textures_gen/bright_grass.png"
const STONE := "res://world/terrain/textures_gen/snow.png"     # (near white, low contrast: tinted, the painting's pale masonry)
const TOON_WATER := "res://addons/godotshaders/toon_water.gdshader"
const FALLS := "res://world/canterlot/waterfall.gdshader"
const WATER_MASK := 1 << 15


func _init() -> void:
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SRC))
	var groups: Dictionary = doc.groups
	var root := Node3D.new(); root.name = "CanterlotPlatform"
	var body := StaticBody3D.new(); body.name = "Ground"
	root.add_child(body); body.owner = root
	var total := 0
	for name in groups:
		var g: Dictionary = groups[name]
		var mesh := _mesh(g)
		total += int(g.indices.size() / 3)
		if not g.get("hidden", false):
			var mi := MeshInstance3D.new(); mi.name = String(name).capitalize(); mi.mesh = mesh
			mi.material_override = _material(name)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if g.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi); mi.owner = root
			if name == "water":
				mi.add_to_group("navigation_water", true)
				var wet := StaticBody3D.new(); wet.name = "WaterDepth"
				wet.collision_layer = WATER_MASK; wet.collision_mask = 0
				mi.add_child(wet); wet.owner = root
				var ws := CollisionShape3D.new(); ws.name = "Shape"; ws.shape = mesh.create_trimesh_shape()
				wet.add_child(ws); ws.owner = root
		if g.collide:
			var shape := CollisionShape3D.new(); shape.name = "Shape_" + String(name)
			shape.shape = mesh.create_trimesh_shape()
			body.add_child(shape); shape.owner = root
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	var scene := PackedScene.new(); scene.pack(root)
	var err := ResourceSaver.save(scene, OUT, ResourceSaver.FLAG_COMPRESS)
	print("CANTERLOT_BLOCKOUT ", OUT, " groups ", groups.size(), " triangles ", total, " save ", err)
	quit()


func _mesh(g: Dictionary) -> ArrayMesh:
	var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array()
	var vs: Array = g.vertices; var ns: Array = g.normals; var us: Array = g.uvs
	for i in range(0, vs.size(), 3):
		v.append(Vector3(vs[i], vs[i + 1], vs[i + 2])); n.append(Vector3(ns[i], ns[i + 1], ns[i + 2]))
	for i in range(0, us.size(), 2):
		uv.append(Vector2(us[i], us[i + 1]))
	# Godot's front faces wind clockwise seen from outside: the source winds them counter-clockwise
	var idx := PackedInt32Array(); var src: Array = g.indices
	for i in range(0, src.size(), 3):
		idx.append(int(src[i])); idx.append(int(src[i + 2])); idx.append(int(src[i + 1]))
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v; arrays[Mesh.ARRAY_NORMAL] = n; arrays[Mesh.ARRAY_TEX_UV] = uv; arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _material(name: String) -> Material:
	match name:
		"grass":       # tinted to the terrain's city ground beside it
			return _textured(GRASS, 1.0 / 6.0, Color(0.72, 0.76, 0.8))
		"stone":       # the pony-made white/ivory masonry of the walls, docks and bowls
			return _textured(STONE, 1.0 / 9.0, Color(0.97, 0.93, 0.85), 0.06)
		"trim", "steps":
			return _textured(STONE, 1.0 / 5.0, Color(0.9, 0.87, 0.95), 0.05)     # (a touch of the painting's lilac)
		"roof":
			var r := StandardMaterial3D.new(); r.albedo_color = Color(0.46, 0.33, 0.66); r.roughness = 0.6
			return r
		"water":
			var w := ShaderMaterial.new(); w.shader = load(TOON_WATER)
			w.set_shader_parameter("wave_amplitude", 0.03); w.set_shader_parameter("wave_frequency", 0.9)
			w.set_shader_parameter("tile", Vector2(18.0, 18.0)); w.set_shader_parameter("distortion_speed", 1.2)
			w.set_shader_parameter("water_transparency", 0.75); w.set_shader_parameter("water_depth_factor", 0.35)
			w.set_shader_parameter("foam_width", 0.35)
			return w
		"falls":
			var f := ShaderMaterial.new(); f.shader = load(FALLS)
			return f
	return StandardMaterial3D.new()


func _textured(texture: String, scale: float, tint: Color, lift := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(texture)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_BACK
	if lift > 0.0:            # (masonry in shade stays pale, as the painting's)
		m.emission_enabled = true
		m.emission = tint * lift
	return m
