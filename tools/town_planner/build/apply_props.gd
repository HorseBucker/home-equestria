extends SceneTree
## Build step 6 (applying half): the town's own trees and street furniture where plan_props.py put them
## (build/out/props.json).
##   godot --headless --xr-mode off --path <project> --script res://tools/town_planner/build/apply_props.gd
## - world/props/ponyville/town_trees.scn: its trees (trunk, crown, collider) reused as patterns, set at the
##   new spots in turn.
## - world/props/ponyville/outdoor_props.scn: benches, tables, street lamps, flowerbeds and daisies, each an
##   instance of its own scene, as before; the root keeps its script (the lamps' dusk controller).
## Run it on the scenes from git.

const PROPS := "res://tools/town_planner/build/out/props.json"
const TREES := "res://world/props/ponyville/town_trees.scn"
const OUTDOOR := "res://world/props/ponyville/outdoor_props.scn"
const KINDS := {"bench": "res://world/props/ponyville/bench.scn", "table": "res://world/props/ponyville/table.scn",
	"streetlamp": "res://world/props/ponyville/streetlamp.scn", "flowerbed": "res://world/props/ponyville/flowerbed.scn",
	"daisy": "res://world/props/ponyville/daisy.scn"}


func _init() -> void:
	var props: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PROPS))
	# ---- trees: each is a collider (tree_NNN) and two meshes beside it at its spot (near "_part0", far "_far") ----
	var trees_root: Node3D = (load(TREES) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	var colliders: Array[Node3D] = []
	var meshes: Array[Node3D] = []
	for c in trees_root.get_children():
		if c is StaticBody3D: colliders.append(c)
		elif c is MeshInstance3D: meshes.append(c)
	var patterns: Array = []          # [collider, [meshes]]
	for col in colliders:
		var mine: Array[Node3D] = []
		for m in meshes:
			if Vector2(m.position.x - col.position.x, m.position.z - col.position.z).length() < 0.2: mine.append(m)
		patterns.append([col, mine])
	for c in trees_root.get_children(): trees_root.remove_child(c)
	var n := 0
	for t: Dictionary in props.trees:
		var pattern: Array = patterns[n % patterns.size()]
		n += 1
		var col: Node3D = pattern[0]
		var at := Vector3(float(t.x), float(t.y), float(t.z))
		var spin := Basis(Vector3.UP, float(t.yaw))
		var tree := col.duplicate() as Node3D
		tree.name = "tree_%03d" % n
		tree.position = at
		trees_root.add_child(tree); _own(tree, trees_root)
		var k := 0
		for m: Node3D in pattern[1]:
			var mesh := m.duplicate() as Node3D
			mesh.name = "%s_%s" % [tree.name, "far" if str(m.name).ends_with("_far") else "part%d" % k]
			k += 1
			mesh.transform = Transform3D(spin * m.transform.basis, at + spin * (m.position - col.position))
			trees_root.add_child(mesh); _own(mesh, trees_root)
	for pattern in patterns:
		(pattern[0] as Node).free()
		for m: Node in pattern[1]: m.free()
	for m in meshes:
		if is_instance_valid(m) and m.get_parent() == null: m.free()
	var err := _save(trees_root, TREES)
	print("TREES ", n, " from ", patterns.size(), " patterns, save ", err)
	trees_root.free()
	# ---- street furniture ----
	var outdoor: Node3D = (load(OUTDOOR) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	var script: Script = outdoor.get_script()
	for c in outdoor.get_children():
		outdoor.remove_child(c); c.free()
	var counts := {}
	var scenes := {}
	for p: Dictionary in props.outdoor:
		var kind := str(p.kind)
		if not scenes.has(kind): scenes[kind] = load(KINDS[kind])
		var node: Node3D = (scenes[kind] as PackedScene).instantiate()
		counts[kind] = int(counts.get(kind, 0)) + 1
		node.name = "%s_%02d" % [kind, counts[kind]]
		node.position = Vector3(float(p.x), float(p.y), float(p.z))
		node.rotation.y = float(p.yaw)
		outdoor.add_child(node); node.owner = outdoor
	err = _save(outdoor, OUTDOOR)
	print("OUTDOOR ", counts, " script kept ", outdoor.get_script() == script and script != null, ", save ", err)
	outdoor.free()
	quit()


func _own(node: Node, owner_node: Node) -> void:
	node.owner = owner_node
	if node.scene_file_path != "": return      # an instance keeps its own children
	for c in node.get_children(): _own(c, owner_node)


func _save(root_node: Node, path: String) -> int:
	var packed := PackedScene.new()
	var err := packed.pack(root_node)
	if err != OK: return err
	var compressed := FileAccess.get_file_as_bytes(path).slice(0, 4).get_string_from_ascii() == "RSCC"
	return ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS if compressed else 0)
