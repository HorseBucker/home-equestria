extends SceneTree
## Probe for the Sgt. Reckless mod: hair rig bone names, and body/head geometry dumps for painting
## her coat texture (socks, blaze). Run: godot --headless --path . -s res://tools/mods/sgt_reckless/probe.gd -- <out dir>

const HAIRS := {
	"amethyst": "res://world/characters/background/amethyst_star_hair.scn",
	"derpy": "res://world/characters/background/derpy_hooves_hair.scn",
	"minuette": "res://world/characters/background/minuette_hair.scn",
	"applejack": "res://world/characters/mane6/applejack_devkit_hair.glb",
}

func _init() -> void:
	var out_dir := "user://reckless_probe"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0: out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var report := {}
	for key: String in HAIRS:
		var scene: Node = (load(HAIRS[key]) as PackedScene).instantiate()
		var info := {"meshes": [], "skeletons": []}
		for sk: Node in scene.find_children("*", "Skeleton3D", true, false):
			var s := sk as Skeleton3D
			var names: Array = []
			for b in s.get_bone_count(): names.append(s.get_bone_name(b))
			info.skeletons.append({"path": str(scene.get_path_to(s)), "bones": names})
		for m: Node in scene.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var mats: Array = []
			for si in (mi.mesh.get_surface_count() if mi.mesh else 0):
				var mat := mi.mesh.surface_get_material(si)
				var desc := "null"
				if mat is BaseMaterial3D:
					desc = "%s tex=%s col=%s" % [mat.resource_name, (mat as BaseMaterial3D).albedo_texture.resource_path if (mat as BaseMaterial3D).albedo_texture else "-", (mat as BaseMaterial3D).albedo_color.to_html()]
				elif mat != null: desc = mat.get_class()
				mats.append(desc)
			var binds: Array = []
			if mi.skin:
				for i in mi.skin.get_bind_count(): binds.append(mi.skin.get_bind_name(i))
			info.meshes.append({"name": mi.name, "path": str(scene.get_path_to(mi)), "skeleton": str(mi.skeleton), "binds": binds.size(), "bind_names_sample": binds.slice(0, 6), "materials": mats})
		report[key] = info
		scene.free()
	# Body mesh and head mesh geometry.
	var body: Node = (load("res://world/characters/hybrid_mare/body.glb") as PackedScene).instantiate()
	var bodyinfo := []
	for m: Node in body.find_children("*", "MeshInstance3D", true, false):
		bodyinfo.append(str(m.name))
	report["body_meshes"] = bodyinfo
	var mare := body.find_child("MareBody", true, false) as MeshInstance3D
	if mare: _dump(mare, out_dir + "/body")
	var sk := body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var bones := {}
	for b in sk.get_bone_count():
		bones[sk.get_bone_name(b)] = _v(sk.get_bone_global_rest(b).origin)
	report["body_bones"] = bones
	report["body_mesh_xform"] = str(mare.global_transform) if mare else ""
	body.free()
	var head: Node = (load("res://world/characters/openpony/openpony.glb") as PackedScene).instantiate()
	var headinfo := []
	for m: Node in head.find_children("*", "MeshInstance3D", true, false):
		headinfo.append(str(m.name))
		if str(m.name) == "Head": _dump(m as MeshInstance3D, out_dir + "/head")
	report["head_meshes"] = headinfo
	head.free()
	var f := FileAccess.open(out_dir + "/report.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	print("probe written to ", ProjectSettings.globalize_path(out_dir))
	quit()

func _v(p: Vector3) -> Array: return [p.x, p.y, p.z]

func _dump(mi: MeshInstance3D, base: String) -> void:
	var mesh := mi.mesh
	var meta := {"surfaces": []}
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var f := FileAccess.open("%s_%d.bin" % [base, s], FileAccess.WRITE)
		f.store_32(pts.size()); f.store_32(idx.size()); f.store_32(uv.size())
		for p in pts: f.store_float(p.x); f.store_float(p.y); f.store_float(p.z)
		for n in nrm: f.store_float(n.x); f.store_float(n.y); f.store_float(n.z)
		for t in uv: f.store_float(t.x); f.store_float(t.y)
		for i in idx: f.store_32(i)
		f.close()
		var mat := mesh.surface_get_material(s)
		meta.surfaces.append({"verts": pts.size(), "tris": idx.size() / 3, "uv": uv.size(), "material": (mat.resource_name if mat else "null"),
			"tex": ((mat as BaseMaterial3D).albedo_texture.resource_path if mat is BaseMaterial3D and (mat as BaseMaterial3D).albedo_texture else "-")})
	var f2 := FileAccess.open(base + "_meta.json", FileAccess.WRITE)
	f2.store_string(JSON.stringify(meta, "\t")); f2.close()
