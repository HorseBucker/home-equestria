extends Node3D
## Photographs Sgt. Reckless with each hair variant: three-quarter front, face close-up, side, back.
## Run (windowed): godot --path . res://tools/mods/sgt_reckless/portrait.tscn -- --out <dir> [--variants a,b] [--scale 1.0]

const SCENE := "res://mods/sgt_reckless/sgt_reckless.tscn"
const HAIR := "res://mods/sgt_reckless/hair/reckless_%s.scn"
const SHOTS := {
	"three_quarter": [Vector3(-1.25, 0.95, -1.55), Vector3(0, 0.55, -0.05), 40.0],
	"face": [Vector3(-0.32, 0.98, -1.05), Vector3(0, 0.86, -0.32), 32.0],
	"front": [Vector3(0.0, 0.93, -1.0), Vector3(0, 0.84, -0.3), 28.0],
	"snout_side": [Vector3(0.95, 0.88, -0.5), Vector3(0, 0.82, -0.4), 24.0],
	"snout_low": [Vector3(-0.45, 0.7, -1.05), Vector3(0, 0.8, -0.38), 26.0],
	"side": [Vector3(2.1, 0.75, 0.05), Vector3(0, 0.52, 0.05), 38.0],
	"back": [Vector3(1.0, 1.1, 1.7), Vector3(0, 0.55, 0.15), 40.0],
	"flank_left": [Vector3(-1.25, 0.65, 0.25), Vector3(0, 0.52, 0.2), 26.0],
	"flank_right": [Vector3(1.25, 0.65, 0.25), Vector3(0, 0.52, 0.2), 26.0],
}

var out_dir := "user://reckless_portraits"
var variants: Array = ["applejack", "amethyst", "minuette", "derpy"]
var pony_scale := 1.0
## Coat colours to try ("" = her own); each gets every shot.
var coats: Array = [""]
## A cutie mark texture to try in place of hers ("" = her own).
var mark := ""
## The sun's rotation in degrees (x, y): the default lights her from the front left.
var sun_rotation := Vector2(-40, 150)
var camera: Camera3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size(): out_dir = args[i + 1]
		if args[i] == "--variants" and i + 1 < args.size(): variants = Array(args[i + 1].split(","))
		if args[i] == "--scale" and i + 1 < args.size(): pony_scale = float(args[i + 1])
		if args[i] == "--coats" and i + 1 < args.size(): coats = Array(args[i + 1].split(","))
		if args[i] == "--mark" and i + 1 < args.size(): mark = args[i + 1]
		if args[i] == "--sun" and i + 1 < args.size(): sun_rotation = Vector2(float(args[i + 1].get_slice(",", 0)), float(args[i + 1].get_slice(",", 1)))
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(1100, 1100)
	_stage()
	await get_tree().create_timer(1.0).timeout
	for variant: String in variants:
		for coat: String in coats:
			await _shoot(variant, coat)
	# The game's quit path waits on services this bare scene never started.
	OS.kill(OS.get_process_id())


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
	sun.rotation_degrees = Vector3(sun_rotation.x, sun_rotation.y, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new(); box.size = Vector3(20, 1, 20)
	shape.shape = box; shape.position = Vector3(0, -0.5, 0)
	floor.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new(); plane.size = Vector2(20, 20)
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.55, 0.72, 0.45)
	plane.material = mat
	mesh.mesh = plane
	floor.add_child(mesh)
	add_child(floor)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true


func _shoot(variant: String, coat := "") -> void:
	var pony: Node3D = (load(SCENE) as PackedScene).instantiate()
	var identity: Resource = (pony.get("identity") as Resource).duplicate()
	if variant.contains("|"):   # "<scene path>|<prefix>": a hair scene as it is
		identity.set("hair_scene", variant.get_slice("|", 0)); identity.set("hair_prefix", variant.get_slice("|", 1))
	else:
		identity.set("hair_scene", HAIR % variant)
	if not coat.is_empty():
		# Shade and outline keep her own ratios to the fill.
		var fill := Color(coat)
		var own_fill: Color = identity.get("coat_fill")
		var own_shade: Color = identity.get("coat_shade")
		var own_line: Color = identity.get("coat_line")
		identity.set("coat_fill", fill)
		identity.set("coat_shade", Color(fill.r * own_shade.r / own_fill.r, fill.g * own_shade.g / own_fill.g, fill.b * own_shade.b / own_fill.b))
		identity.set("coat_line", Color(fill.r * own_line.r / own_fill.r, fill.g * own_line.g / own_fill.g, fill.b * own_line.b / own_fill.b))
	if not mark.is_empty(): identity.set("cutie_mark", load(mark))
	pony.set("identity", identity)
	# The near-distance merge caches one plan per identity: keep each variant's apart.
	pony.set_meta(&"geometry_variant", variant + coat)
	add_child(pony)
	pony.global_position = Vector3.ZERO
	if pony.has_method("set_body_scale") and pony_scale != 1.0: pony.call("set_body_scale", pony_scale)
	for i in 90:
		await get_tree().physics_frame
		pony.global_position = Vector3(0, pony.global_position.y, 0)
		pony.rotation = Vector3.ZERO
		# Eyes held fully open for the pictures: no blinks, no idle lid moods.
		if i == 0:
			var motion: Object = pony.get("eye_motion")
			if motion != null: motion.set("blink_enabled", false)
			var faces: Object = pony.get("expressions")
			if faces != null: faces.set("idle_lids_enabled", false)
	for shot: String in SHOTS:
		var spec: Array = SHOTS[shot]
		var k := pony_scale
		camera.fov = float(spec[2])
		camera.look_at_from_position((spec[0] as Vector3) * k, (spec[1] as Vector3) * k)
		for i in 8: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png(out_dir.path_join("%s%s_%s.png" % [variant.get_file().get_basename() if variant.contains("|") else variant, ("_" + coat) if not coat.is_empty() else "", shot]))
	print("[portrait] %s done" % variant)
	pony.queue_free()
	await get_tree().process_frame
