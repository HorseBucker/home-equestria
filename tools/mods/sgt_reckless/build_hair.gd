extends SceneTree
## Builds Sgt. Reckless's hair scenes: a mane taken from one resident's hair, on Amethyst Star's
## hair rig with Amethyst Star's tail. Writes res://mods/sgt_reckless/hair/reckless_<mane>.scn.
## Run: godot --headless --path . -s res://tools/mods/sgt_reckless/build_hair.gd
##
## The hair link (hybrid_hair_link.gd) poses mChest/mNeck/mHead straight from the pony's head
## skeleton, so a mane is placed by its own skin binds, whatever its rig. The near-distance merge
## (hybrid_near_mesh.gd) draws every hair mesh of a rig with ONE shared skin, so the grafted mane
## cannot keep its own: its vertices are re-expressed for the base rig's skin instead
## (v' = sum of weight * base_bind^-1 * source_bind * v over its bones), and it shares that skin.
## A bone the base rig lacks (Applejack's mTorso, unweighted) goes to its nearest ancestor there.
## Node names keep the base's prefix (AmethystStarDevkitMane...), the prefix the identity names.

const BASE := "res://world/characters/background/amethyst_star_hair.scn"
const BASE_PREFIX := "AmethystStar"
const MANES := {
	"applejack": ["res://world/characters/mane6/applejack_devkit_hair.glb", "Applejack"],
	"minuette": ["res://world/characters/background/minuette_hair.scn", "Minuette"],
	"derpy": ["res://world/characters/background/derpy_hooves_hair.scn", "DerpyHooves"],
	"amethyst": [BASE, BASE_PREFIX],
}
const OUT := "res://mods/sgt_reckless/hair/reckless_%s.scn"


func _init() -> void:
	for key: String in MANES:
		var spec: Array = MANES[key]
		var base: Node3D = (load(BASE) as PackedScene).instantiate()
		var base_skeleton := base.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		if key != "amethyst":
			var source: Node3D = (load(spec[0]) as PackedScene).instantiate()
			var source_skeleton := source.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
			for suffix: String in ["", "LOD1"]:
				var old := base.find_child(BASE_PREFIX + "DevkitMane" + suffix, true, false)
				var old_parent: Node = old.get_parent() if old != null else base_skeleton
				if old != null: old.get_parent().remove_child(old); old.free()
				var mane := source.find_child(str(spec[1]) + "DevkitMane" + suffix, true, false) as MeshInstance3D
				if mane == null: push_error("%s: no %sDevkitMane%s" % [key, spec[1], suffix]); continue
				var copy := MeshInstance3D.new()
				copy.name = BASE_PREFIX + "DevkitMane" + suffix
				var base_skin := _base_skin(base)
				copy.mesh = _rebound_mesh(mane, source_skeleton, base_skin, base_skeleton)
				copy.skin = base_skin
				copy.cast_shadow = mane.cast_shadow
				copy.visible = mane.visible
				old_parent.add_child(copy)
				copy.owner = base
				copy.skeleton = copy.get_path_to(base_skeleton)
			source.free()
		var packed := PackedScene.new()
		var err := packed.pack(base)
		if err != OK: push_error("pack %s: %s" % [key, err]); continue
		var path := OUT % key
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
		err = ResourceSaver.save(packed, path)
		print("%s -> %s (%s)" % [key, path, error_string(err)])
		base.free()
	quit()


## A node's transform relative to the scene root (scenes here are not in a tree).
func _to(node: Node, root: Node) -> Transform3D:
	var out := Transform3D.IDENTITY
	var at := node
	while at != null and at != root:
		if at is Node3D: out = (at as Node3D).transform * out
		at = at.get_parent()
	return out


## The skin the base rig's own hair meshes share (the one the near-distance merge picks).
func _base_skin(base: Node) -> Skin:
	var tail := base.find_child(BASE_PREFIX + "DevkitTail", true, false) as MeshInstance3D
	return tail.skin


## The mane's mesh with every vertex re-expressed for `base_skin` and its bone indices remapped.
func _rebound_mesh(mane: MeshInstance3D, source_skeleton: Skeleton3D, base_skin: Skin, base_skeleton: Skeleton3D) -> ArrayMesh:
	var from := mane.skin
	var base_index := {}
	for i in base_skin.get_bind_count(): base_index[String(base_skin.get_bind_name(i))] = i
	# Source bind index -> [base bind index, base_bind^-1 * source_bind].
	var map := []
	for i in from.get_bind_count():
		var bone_name := String(from.get_bind_name(i))
		var target := bone_name
		var probe := source_skeleton.find_bone(bone_name)
		while not base_index.has(target) and probe >= 0:
			probe = source_skeleton.get_bone_parent(probe)
			target = source_skeleton.get_bone_name(probe) if probe >= 0 else ""
		if not base_index.has(target): target = String(base_skin.get_bind_name(0))
		if target != bone_name: print("  bind %s -> %s" % [bone_name, target])
		var bi: int = base_index[target]
		map.append([bi, base_skin.get_bind_pose(bi).affine_inverse() * from.get_bind_pose(i)])
	var source := mane.mesh as ArrayMesh
	var out := ArrayMesh.new()
	for s in source.get_surface_count():
		var arrays := source.surface_get_arrays(s)
		var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tan: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / pts.size()
		for v in pts.size():
			var p := Vector3.ZERO; var n := Vector3.ZERO; var t := Vector3.ZERO
			var total := 0.0
			for k in per:
				var w := weights[v * per + k]
				var entry: Array = map[bones[v * per + k]]
				bones[v * per + k] = entry[0]
				if w <= 0.0: continue
				var m: Transform3D = entry[1]
				p += w * (m * pts[v]); n += w * (m.basis * nrm[v])
				if not tan.is_empty(): t += w * (m.basis * Vector3(tan[v * 4], tan[v * 4 + 1], tan[v * 4 + 2]))
				total += w
			if total <= 0.0: continue
			pts[v] = p / total; nrm[v] = n.normalized()
			if not tan.is_empty():
				t = t.normalized(); tan[v * 4] = t.x; tan[v * 4 + 1] = t.y; tan[v * 4 + 2] = t.z
		arrays[Mesh.ARRAY_VERTEX] = pts; arrays[Mesh.ARRAY_NORMAL] = nrm; arrays[Mesh.ARRAY_BONES] = bones
		if not tan.is_empty(): arrays[Mesh.ARRAY_TANGENT] = tan
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, source.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		var material := mane.get_active_material(s)
		out.surface_set_material(s, material)
		out.surface_set_name(s, source.surface_get_name(s))
	return out
