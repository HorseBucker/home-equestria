extends SceneTree
## Canterlot planner: writes the world ground around Canterlot as the game builds it (generated terrain plus the
## published sculpt overlays), for site picking and the wipe.
##   godot --headless --xr-mode off --path <project> --script res://tools/town_planner/canterlot/export_terrain.gd -- --out <dir> [--bounds x0 x1 z0 z1 step]
## Writes <dir>/terrain.json (bounds, step, columns, rows) and <dir>/terrain.f32 (float32, row = z index from the
## north edge, column = x index from the west edge).

var bounds := [-1400.0, 3000.0, -4600.0, 400.0]
var step := 4.0
var out := "res://tools/town_planner/canterlot/data/terrain/"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i >= 0: out = args[i + 1].trim_suffix("/") + "/"
	i = args.find("--bounds")
	if i >= 0:
		bounds = [float(args[i + 1]), float(args[i + 2]), float(args[i + 3]), float(args[i + 4])]
		step = float(args[i + 5])
	var holder := Node3D.new()
	root.add_child(holder)
	var world: Node = load("res://world/terrain/world_terrain.gd").call("ensure", holder)
	for frame in 240:
		await process_frame
	var data: Object = world.terrain.data
	var columns := int((bounds[1] - bounds[0]) / step) + 1
	var rows := int((bounds[3] - bounds[2]) / step) + 1
	var heights := PackedFloat32Array()
	heights.resize(columns * rows)
	var missing := 0
	for row in rows:
		var z: float = bounds[2] + float(row) * step
		for column in columns:
			var h: float = data.get_height(Vector3(bounds[0] + float(column) * step, 0.0, z))
			if not is_finite(h): missing += 1
			heights[row * columns + column] = h
	DirAccess.make_dir_recursive_absolute(out if out.begins_with("res://") == false else ProjectSettings.globalize_path(out))
	var f := FileAccess.open(out + "terrain.f32", FileAccess.WRITE)
	f.store_buffer(heights.to_byte_array()); f.close()
	f = FileAccess.open(out + "terrain.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"bounds": bounds, "step": step, "columns": columns, "rows": rows, "missing": missing}, "\t")); f.close()
	print("CANTERLOT_TERRAIN %d x %d samples, %d without ground" % [columns, rows, missing])
	quit()
