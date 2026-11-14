extends SceneTree
## Pictures of the bare ground and water (no town, no props): the terrain and water the game loads,
## under a plain sky, from a few viewpoints over the plan. Needs a window (not --headless):
##   godot --xr-mode off --path <project> --script res://tools/town_planner/build/capture_ground.gd
## Writes res://tools/town_planner/build/out/captures/*.png, and prints the water's own checks.

const OUT := "res://tools/town_planner/build/out/captures"
## name, eye (x, height above ground, z), look at (x, height above ground, z)
const VIEWS := [
	["overview_from_south", Vector3(110, 260, 230), Vector3(110, 0, -230)],
	["town_from_above", Vector3(60, 90, -60), Vector3(110, 0, -200)],
	["sparkling_lake", Vector3(10, 30, -250), Vector3(70, 0, -380)],
	["town_hall_river", Vector3(150, 2.0, -175), Vector3(230, 0, -150)],
	["fluttershy_hill", Vector3(330, 18, 60), Vector3(408, 0, 1)],
	["west_countryside", Vector3(-110, 25, -120), Vector3(-260, 0, -260)],
	["tranquility_lake", Vector3(-10, 6, -40), Vector3(20, 0, -82)],
	["east_meadow_hills", Vector3(250, 30, -120), Vector3(420, 0, -330)],
	["river_from_the_north", Vector3(330, 25, -430), Vector3(452, 0, -585)],
	["west_river_edge", Vector3(-230, 15, -150), Vector3(-300, 0, -138)],
	["east_river_closeup", Vector3(200, 10, -150), Vector3(215, 0, -235)],
	["probe", Vector3(240, 8, -200), Vector3(258, 0, -255)],
]

var terrain: Node
var water: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var holder := Node3D.new(); holder.name = "GroundCapture"; root.add_child(holder)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new(); var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.35, 0.55, 0.85); sky_mat.sky_horizon_color = Color(0.75, 0.85, 0.95)
	sky.sky_material = sky_mat; e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; e.ambient_light_energy = 0.8
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true; e.fog_density = 0.0006; e.fog_light_color = Color(0.8, 0.87, 0.95)
	env.environment = e; holder.add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, -35, 0); sun.light_energy = 1.2
	sun.shadow_enabled = true; sun.directional_shadow_max_distance = 600.0; holder.add_child(sun)
	var cam := Camera3D.new(); cam.far = 4000.0; cam.fov = 60.0; holder.add_child(cam); cam.make_current()
	cam.position = Vector3(110, 100, 100)
	terrain = load("res://world/terrain/world_terrain.gd").call("ensure", holder)
	for f in 30: await process_frame
	if terrain.terrain.has_method("set_camera"): terrain.terrain.set_camera(cam)
	for f in 200: await process_frame
	water = load("res://world/water/world_water.gd").call("ensure", holder)
	for f in 20: await process_frame
	_check_water()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var only := OS.get_cmdline_user_args()
	for view in VIEWS:
		if not only.is_empty() and not only.has(view[0]): continue
		var eye: Vector3 = view[1]; var at: Vector3 = view[2]
		eye.y += _ground(eye.x, eye.z); at.y += _ground(at.x, at.z)
		cam.position = eye
		cam.look_at(at)
		if terrain.has_method("focus"): terrain.focus(eye)
		for f in 90: await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(OUT + "/" + view[0] + ".png"))
		print("CAPTURE ", view[0])
	quit()


func _ground(x: float, z: float) -> float:
	var h: float = terrain.terrain.data.get_height(Vector3(x, 0, z))
	return h if is_finite(h) else 0.0


## The water's surface against the ground under it: wet cells must stand over lower ground.
func _check_water() -> void:
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/water/ponyville_canals.json"))
	var w := int(doc.width); var d := int(doc.depth)
	var heights := Marshalls.base64_to_raw(String(doc.heights)).to_float32_array()
	var wet := 0; var deep_ok := 0; var shallowest := 99.0; var deepest := 0.0
	for r in range(0, d, 2):
		for c in range(0, w, 2):
			var y := heights[r * w + c]
			if is_nan(y): continue
			var g := _ground(float(doc.origin[0]) + c, float(doc.origin[1]) + r)
			wet += 1
			var depth := y - g
			if depth > 0.05:
				deep_ok += 1; shallowest = minf(shallowest, depth); deepest = maxf(deepest, depth)
	print("WATER canal samples %d, %d over lower ground (the rest are the 2 m reaching under the banks); depth %.2f..%.2f m" % [wet, deep_ok, shallowest, deepest])
	for child in water.get_children():
		if child is MeshInstance3D: print("WATER mesh ", child.name)
	print("WATER river audit ", water.get("river_audit"))
