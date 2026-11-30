extends SceneTree
## Canterlot, stage 2: the "Very Low" quality copy of the terrain (world/terrain/data_half, 2 m regions with the sculpt
## overlays baked in) gets the wiped ground too, at every 2 m sample wipe_site.py touched (out/wipe_half.*).
##   godot --headless --xr-mode off --path <project> --script res://tools/town_planner/canterlot/apply_wipe_half.gd [-- --name mountain]
## (--name mountain bakes build_mountain.py's out/mountain_half.* instead; run it after the wipe's.)
## To undo, restore world/terrain/data_half from git.

const OUT := "res://tools/town_planner/canterlot/out"
const HALF := "res://world/terrain/data_half"
const REGION := 1024


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var name := args[args.find("--name") + 1] if "--name" in args else "wipe"
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OUT + "/%s_half.json" % name))
	var nx := int(meta.columns); var nz := int(meta.rows); var step := int(meta.step)
	var x0 := int(meta.origin[0]); var z0 := int(meta.origin[1])
	var ground := FileAccess.get_file_as_bytes(OUT + "/%s_half.f32" % name).to_float32_array()
	if ground.size() != nx * nz:
		push_error("wipe grid size mismatch"); quit(1); return
	var x1 := x0 + (nx - 1) * step; var z1 := z0 + (nz - 1) * step
	for lz in range(floori(float(z0) / REGION), floori(float(z1) / REGION) + 1):
		for lx in range(floori(float(x0) / REGION), floori(float(x1) / REGION) + 1):
			var path := HALF + "/terrain3d" + _part(lx) + _part(lz) + ".res"
			if not ResourceLoader.exists(path):
				print("no half-res region ", path); continue
			var region: Resource = load(path)
			var size: int = region.get_region_size()
			var texel := REGION / size
			var img: Image = region.get_height_map()
			var count := 0
			for y in size:
				var wz := lz * REGION + y * texel
				if wz < z0 or wz > z1 or (wz - z0) % step != 0: continue
				for x in size:
					var wx := lx * REGION + x * texel
					if wx < x0 or wx > x1 or (wx - x0) % step != 0: continue
					var h := ground[((wz - z0) / step) * nx + (wx - x0) / step]
					if is_nan(h): continue
					img.set_pixel(x, y, Color(h, 0, 0))
					count += 1
			if count == 0: continue
			region.set_location(Vector2i(lx, lz))
			region.set_height_map(img)
			region.calc_height_range()
			region.set_modified(true)
			var err: int = region.save(path)
			print(path, ": ", count, " samples written, height range ", region.get_height_range(), ", save ", err)
	quit()


## terrain3d_00-01.res is (0, -1): "_" before a positive part, "-" before a negative one.
func _part(v: int) -> String:
	return ("_%02d" % v) if v >= 0 else ("-%02d" % -v)
