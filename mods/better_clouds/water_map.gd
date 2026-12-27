extends RefCounted
## Where the rivers, lakes, canals and the sea lie, and how high: a small map of the water's surface
## round the camera (bc_water_map, one metre a pixel) for the ground's puddles (puddles.gd, bc_dry): none
## on a bed under water. Drawn from the game's own water meshes (group navigation_water) on a worker
## thread, again when you've gone a way or water has come or gone. Only looked at while the ground is wet.

const SIZE := 512              # metres and pixels
const STEP := 64.0             # it moves on in steps of this
const SMALL := 8.0             # a basin or a tub narrower than this is no river
const HUGE := 5000.0           # (the sea's own plane: its height fills the rest of the map)

var _corner := Vector2(INF, INF)   # the map's low x/z, as drawn or being drawn
var _count := -1
var _look := 0.0
var _task := -1
var _faces := {}               # water mesh instance id -> its triangles in the world
var _out := PackedFloat32Array()
var _tex: ImageTexture = null


func tick(tree: SceneTree, eye: Vector3, delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task): return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, _out.to_byte_array())
		if _tex == null:
			_tex = ImageTexture.create_from_image(img)
			RenderingServer.global_shader_parameter_set(&"bc_water_map", _tex)
		else: _tex.update(img)
		RenderingServer.global_shader_parameter_set(&"bc_water_box", Vector4(_corner.x, _corner.y, 1.0 / SIZE, 1.0))
	_look -= delta
	var corner := (Vector2(eye.x, eye.z) / STEP).round() * STEP - Vector2.ONE * SIZE * 0.5
	if _look > 0.0 and corner == _corner: return
	_look = 5.0
	var nodes := tree.get_nodes_in_group(&"navigation_water")
	if corner == _corner and nodes.size() == _count: return
	_corner = corner
	_count = nodes.size()
	var area := Rect2(corner, Vector2.ONE * SIZE)
	var use: Array[PackedVector3Array] = []
	var kept := {}
	for n: Node in nodes:
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.is_visible_in_tree(): continue
		var box := mi.global_transform * mi.get_aabb()
		if maxf(box.size.x, box.size.z) < SMALL or maxf(box.size.x, box.size.z) > HUGE: continue
		if not area.intersects(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)): continue
		var id := mi.get_instance_id()
		var tris: PackedVector3Array = _faces.get(id, PackedVector3Array())
		if tris.is_empty(): tris = mi.global_transform * mi.mesh.get_faces()
		kept[id] = tris
		use.append(tris)
	_faces = kept
	var sea := WorldWater.instance.sea_level if is_instance_valid(WorldWater.instance) else -1e6
	_task = WorkerThreadPool.add_task(_draw.bind(use, corner, sea), false, "Better Clouds water map")


## (On a worker thread.) Each triangle, row by row: the highest water over each square metre.
func _draw(use: Array[PackedVector3Array], corner: Vector2, sea: float) -> void:
	var out := PackedFloat32Array()
	out.resize(SIZE * SIZE)
	out.fill(sea)
	for tris: PackedVector3Array in use:
		for i in range(0, tris.size() - 2, 3):
			var a := tris[i]; var b := tris[i + 1]; var c := tris[i + 2]
			var low := minf(a.z, minf(b.z, c.z)) - corner.y
			var high := maxf(a.z, maxf(b.z, c.z)) - corner.y
			if high < 0.0 or low > SIZE: continue
			var up := (b - a).cross(c - a)
			if absf(up.y) < 0.2 * up.length() or up.y == 0.0: continue   # (a waterfall's face, or nothing)
			for row in range(maxi(ceili(low - 0.5), 0), mini(floori(high - 0.5), SIZE - 1) + 1):
				var z := corner.y + row + 0.5
				var x0 := INF
				var x1 := -INF
				for e in 3:
					var p := tris[i + e]
					var q := tris[i + (e + 1) % 3]
					if (p.z <= z) == (q.z <= z): continue
					var x := p.x + (q.x - p.x) * (z - p.z) / (q.z - p.z)
					x0 = minf(x0, x)
					x1 = maxf(x1, x)
				if x0 > x1: continue
				for col in range(maxi(ceili(x0 - corner.x - 0.5), 0), mini(floori(x1 - corner.x - 0.5), SIZE - 1) + 1):
					var y := a.y - (up.x * (corner.x + col + 0.5 - a.x) + up.z * (z - a.z)) / up.y
					var at := row * SIZE + col
					if y > out[at]: out[at] = y
	_out = out


func close() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	RenderingServer.global_shader_parameter_set(&"bc_water_box", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(&"bc_water_map", null)
	_tex = null
	_faces.clear()
	_corner = Vector2(INF, INF)
