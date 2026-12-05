extends Node3D
## How much a pony costs to draw, next to others: for each scene, once she has loaded, the triangles
## and surfaces (about one draw call each) of every visible mesh she shows close up, and the memory
## of the distinct textures her materials use. Prints one COST line per pony.
## Run (windowed): godot --path . res://tools/mods/sgt_reckless/cost_probe.tscn

const SCENES := {
	"sgt_reckless": "res://mods/sgt_reckless/sgt_reckless.tscn",
	"amethyst_star": "res://world/characters/background/amethyst_star.tscn",
	"minuette": "res://world/characters/background/minuette.tscn",
	"lyra_heartstrings": "res://world/characters/background/lyra_heartstrings.tscn",
	"berry_punch": "res://world/characters/background/berry_punch.tscn",
	"cheerilee": "res://world/characters/background/cheerilee.tscn",
	"applejack": "res://world/characters/mane6/applejack.tscn",
	"twilight_sparkle": "res://world/characters/mane6/twilight_sparkle.tscn",
	"rarity": "res://world/characters/mane6/rarity.tscn",
	"rainbow_dash": "res://world/characters/hybrid_mare/hybrid_mare.tscn",
}


func _ready() -> void:
	var camera := Camera3D.new(); add_child(camera); camera.current = true
	camera.look_at_from_position(Vector3(0, 1, -3), Vector3(0, 0.6, 0))
	var sun := DirectionalLight3D.new(); add_child(sun)
	var floor := StaticBody3D.new(); var shape := CollisionShape3D.new(); var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20); shape.shape = box; shape.position = Vector3(0, -0.5, 0); floor.add_child(shape); add_child(floor)
	for id: String in SCENES:
		var pony: Node3D = (load(SCENES[id]) as PackedScene).instantiate()
		add_child(pony)
		for i in 120:
			await get_tree().physics_frame
			pony.global_position = Vector3(0, pony.global_position.y, 0)
		print(_cost(id, pony))
		pony.queue_free()
		for i in 5: await get_tree().process_frame
	OS.kill(OS.get_process_id())


func _cost(id: String, pony: Node) -> String:
	var tris := 0
	var surfaces := 0
	var textures := {}
	var parts := PackedStringArray()
	for node: Node in pony.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree(): continue
		var mesh_tris := 0
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			var count: int = (index as PackedInt32Array).size() if index is PackedInt32Array and (index as PackedInt32Array).size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			mesh_tris += count / 3
			surfaces += 1
			var material := mi.get_active_material(s)
			if material is ShaderMaterial:
				for uniform: Dictionary in (material as ShaderMaterial).shader.get_shader_uniform_list():
					var value: Variant = (material as ShaderMaterial).get_shader_parameter(uniform.name)
					if value is Texture2D: textures[value] = true
			elif material is BaseMaterial3D and (material as BaseMaterial3D).albedo_texture != null:
				textures[(material as BaseMaterial3D).albedo_texture] = true
		tris += mesh_tris
		parts.append("%s %d" % [mi.name, mesh_tris])
	var bytes := 0
	for texture: Texture2D in textures:
		var image := texture.get_image()
		if image != null: bytes += image.get_data_size()
	return "COST %s: %d triangles, %d surfaces, %d textures %.1f MB | %s" % [id, tris, surfaces, textures.size(), bytes / 1048576.0, ", ".join(parts)]
