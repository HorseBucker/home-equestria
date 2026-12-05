extends Node3D
## Eye study for Sgt. Reckless: face close-ups at several iris/pupil sizes and iris colours, with the
## brighter iris shading (eye_masks.py) and a little self-glow; plus the game's own eye for
## comparison. Writes <out>/<size>_<colour>.png and <out>/baseline.png.
## Run (windowed): godot --path . res://tools/mods/sgt_reckless/eye_lab.tscn -- --out <dir>

const SCENE := "res://mods/sgt_reckless/sgt_reckless.tscn"
const MASKS := "res://tools/mods/sgt_reckless/eye_study/tint_%s_bright.png"
const PUPIL_METRIC := Vector3(8.846705, 0.007479, 8.110767)   # iris.gdshader default
## name: [iris_scale (game 0.68), pupil size (1 = game)]
var SIZES := {
	"S1_game_size": [0.68, 1.0],
	"S2_show": [0.78, 0.70],
	"S3_big_show": [0.88, 0.60],
}
var COLOURS := {
	"A_sunbeam": "FFD84A",
	"B_marigold": "FFB21E",
	"C_honey_amber": "F59E1B",
	"D_lemon_gold": "FFE66A",
}
const GLOW := 0.22
const CAMERA := [Vector3(0.0, 0.86, -0.92), Vector3(0, 0.83, -0.3), 24.0]

var out_dir := "user://eye_study"
var camera: Camera3D
var masks := {}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size(): out_dir = args[i + 1]
		# --sizes name:iris:pupil,...  --colours name:HEX,...  (replace the presets above)
		if args[i] == "--sizes" and i + 1 < args.size():
			SIZES = {}
			for item in args[i + 1].split(","): SIZES[item.get_slice(":", 0)] = [float(item.get_slice(":", 1)), float(item.get_slice(":", 2))]
		if args[i] == "--colours" and i + 1 < args.size():
			COLOURS = {}
			for item in args[i + 1].split(","): COLOURS[item.get_slice(":", 0)] = item.get_slice(":", 1)
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(900, 900)
	for side in ["L", "R"]:
		masks[side] = ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path(MASKS % side)))
	_stage()
	var pony: Node3D = (load(SCENE) as PackedScene).instantiate()
	add_child(pony)
	for i in 120:
		await get_tree().physics_frame
		pony.global_position = Vector3(0, pony.global_position.y, 0)
		pony.rotation = Vector3.ZERO
	camera.fov = CAMERA[2]
	camera.look_at_from_position(CAMERA[0], CAMERA[1])
	# Eyes held open for the pictures.
	var motion: Object = pony.get("eye_motion")
	if motion != null: motion.set("blink_enabled", false)
	var head: Node = pony.get("head")
	var eyes: Array = []
	for material: Variant in head.get("_eye_layers"):
		if (material as ShaderMaterial).has_meta("show_iris"): eyes.append(material)
	print("[eye_lab] %d iris materials" % eyes.size())
	await _shoot("baseline")
	var defaults := {}
	for eye: ShaderMaterial in eyes: defaults[eye] = eye.get_shader_parameter("tint_mask")
	for size: String in SIZES:
		for colour: String in COLOURS:
			for eye: ShaderMaterial in eyes:
				var spec: Array = SIZES[size]
				eye.set_shader_parameter("iris_scale", float(spec[0]))
				# A smaller pupil: its ellipse metric grows by 1/size^2 (dilation still applies on top).
				eye.set_shader_parameter("pupil_metric", PUPIL_METRIC / (float(spec[1]) * float(spec[1])))
				eye.set_shader_parameter("iris_color", Color(COLOURS[colour]))
				eye.set_shader_parameter("tint_mask", masks["L" if bool(eye.get_meta("left_eye", false)) else "R"])
				eye.set_shader_parameter("glow", GLOW)
			await _shoot("%s_%s" % [size, colour])
	OS.kill(OS.get_process_id())


## The best of a few frames: the one with the most iris showing (skips blinks).
func _shoot(name: String) -> void:
	var best: Image = null
	var best_score := -1
	for attempt in 5:
		for i in 12: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var score := 0
		for y in range(300, 600, 4):
			for x in range(150, 750, 4):
				var c := image.get_pixel(x, y)
				if c.r > 0.55 and c.g > 0.35 and c.b < 0.45 and c.r - c.b > 0.35: score += 1
		if score > best_score: best_score = score; best = image
	best.save_png(out_dir.path_join(name + ".png"))
	print("[eye_lab] ", name)


func _stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.78, 0.86, 0.95)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.88, 0.95)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 150, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new(); box.size = Vector3(20, 1, 20)
	shape.shape = box; shape.position = Vector3(0, -0.5, 0)
	floor.add_child(shape)
	add_child(floor)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
