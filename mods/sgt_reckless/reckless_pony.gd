extends "res://world/characters/background/background_pony.gd"
## Sgt. Reckless: an ordinary background resident with her own markings and one-colour hair.
##
## Markings: four stockings and a blaze, painted as overlay layers on the body's and the head's UVs
## (textures/body_marks.png, head_marks.png: the marking colour with alpha for coverage; made by
## tools/mods/sgt_reckless/paint_coat.py). At load each is laid over her coat colour into one
## texture (cached per colour). The cel coat shader multiplies its fill by its texture in light and
## shadow, so each coat material gets a white fill, that texture, and her coat's shade ratio.
##
## Hair: a mane on Amethyst Star's rig and tail (hair/reckless_<mane>.scn, built by
## tools/mods/sgt_reckless/build_hair.gd), recoloured to one blonde here.
##
## Eyes, after her show-style reference (eye study 2026-12-04, tools/mods/sgt_reckless/eye_lab.tscn):
## a larger iris (0.78 of the art, the game's 0.68), a pupil at 88 % of the shader's own ellipse
## (its metric grows by 1/0.88^2; her expressions still dilate it on top), a brighter iris shading mask
## (textures/eye_tint_*.png: the game's gradient raised from 0.25-0.65 to 0.60-1.0, with a thin dark
## rim; eye_masks.py) and a little self-glow so they stay bright in shade. Set on her own head's
## show-iris materials, so no other pony changes.

const BODY_MARKS := preload("res://mods/sgt_reckless/textures/body_marks.png")
const HEAD_MARKS := preload("res://mods/sgt_reckless/textures/head_marks.png")
## Her mane and tail, all one colour.
@export var hair_color := Color("fbf1b4")
## Coat textures by "<layer>|<coat colour>", shared by every copy of her with that coat.
static var _coats := {}

const EYE_TINTS := {"L": preload("res://mods/sgt_reckless/textures/eye_tint_L.png"), "R": preload("res://mods/sgt_reckless/textures/eye_tint_R.png")}
const IRIS_SCALE := 0.78
const PUPIL_SIZE := 0.88
const EYE_GLOW := 0.22
## iris.gdshader's own pupil ellipse.
const PUPIL_METRIC := Vector3(8.846705, 0.007479, 8.110767)
var _eyes_waiting := false


## The head dresses its coat, mouth and lids here when she loads and on every re-dress. Its eye
## materials can come later than that, so her eye settings are retried for a few seconds.
func _dress_head() -> void:
	super()
	_wait_for_eyes()


func _wait_for_eyes() -> void:
	if _eyes_waiting: return
	_eyes_waiting = true
	for attempt in 40:
		if not is_inside_tree(): break
		if _dress_eyes() >= 2: break
		await get_tree().create_timer(0.25).timeout
		if not is_instance_valid(self): return
	_eyes_waiting = false


## Her eye settings on each show-iris material of her head; returns how many have them.
func _dress_eyes() -> int:
	var done := 0
	if head == null or not is_instance_valid(head): return done
	var layers: Variant = head.get("_eye_layers")
	if not layers is Array: return done
	for material: Variant in layers:
		var eye := material as ShaderMaterial
		if eye == null or not eye.has_meta("show_iris"): continue
		done += 1
		if eye.get_meta("reckless_eyes", false): continue
		eye.set_meta("reckless_eyes", true)
		eye.set_shader_parameter("iris_scale", IRIS_SCALE)
		# The game mirrors the ellipse's tilt for one eye (openpony_mare.gd): keep its sign.
		var current: Variant = eye.get_shader_parameter("pupil_metric")
		var tilt := -1.0 if current is Vector3 and (current as Vector3).y < 0.0 else 1.0
		var metric := Vector3(PUPIL_METRIC.x, PUPIL_METRIC.y * tilt, PUPIL_METRIC.z) / (PUPIL_SIZE * PUPIL_SIZE)
		eye.set_shader_parameter("pupil_metric", metric)
		eye.set_shader_parameter("tint_mask", EYE_TINTS["L" if bool(eye.get_meta("left_eye", false)) else "R"])
		eye.set_shader_parameter("glow", EYE_GLOW)
	return done


func _apply_show_shading(model: Node) -> void:
	super._apply_show_shading(model)
	var meshes: Array = [model] if model is MeshInstance3D else model.find_children("*", "MeshInstance3D", true, false)
	for node: Variant in meshes:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mesh_name := String(mi.name)
		if mesh_name.begins_with("MareBody"):
			for surface in mi.mesh.get_surface_count(): _coat_texture(mi, surface, _coat_with(BODY_MARKS))
		elif mesh_name == "Head":
			# The drawn eyelids take the head's fill once (openpony_mare.gd _ready_show_lid): let
			# them read her plain coat before the head's fill turns white.
			if head != null and not bool(head.get("_lid_coat_ready")) and head.has_method("_ready_show_lid"):
				head.call("_ready_show_lid")
			for surface in mi.mesh.get_surface_count():
				var source: Material = mi.mesh.surface_get_material(surface)
				if source == null: continue
				var part := source.resource_name
				if part.ends_with(" Head") or part.ends_with(" Snout"): _coat_texture(mi, surface, _coat_with(HEAD_MARKS))
		elif identity != null and mesh_name.begins_with(identity.hair_prefix + "Devkit"):
			for surface in mi.mesh.get_surface_count(): _one_colour_hair(mi, surface)


## Her coat colour with a marking layer laid over it, as a texture with mipmaps.
func _coat_with(marks: Texture2D) -> Texture2D:
	var key := "%s|%s" % [marks.resource_path, coat_fill().to_html(false)]
	if _coats.has(key): return _coats[key]
	var layer := marks.get_image()
	if layer.is_compressed(): layer.decompress()
	if layer.has_mipmaps(): layer.clear_mipmaps()
	layer.convert(Image.FORMAT_RGBA8)
	var coat := Image.create_empty(layer.get_width(), layer.get_height(), false, Image.FORMAT_RGBA8)
	coat.fill(Color(coat_fill(), 1.0))
	coat.blend_rect(layer, Rect2i(Vector2i.ZERO, layer.get_size()), Vector2i.ZERO)
	coat.generate_mipmaps()
	var texture := ImageTexture.create_from_image(coat)
	_coats[key] = texture
	return texture


## The coat material of one surface, on a copy: white fill, her texture, her shade ratio.
func _coat_texture(mi: MeshInstance3D, surface: int, texture: Texture2D) -> void:
	var active := mi.get_active_material(surface) as ShaderMaterial
	if active == null or active.get_shader_parameter("base_texture") == texture: return
	var material := active.duplicate() as ShaderMaterial
	material.set_shader_parameter("base_texture", texture)
	material.set_shader_parameter("color", Color.WHITE)
	var shadow: Variant = material.get_shader_parameter("shadow_color")
	if shadow is Color and (shadow as Color).a > 0.0:
		var fill := coat_fill(); var shade := coat_shade()
		material.set_shader_parameter("shadow_color", Color(shade.r / maxf(fill.r, 0.001), shade.g / maxf(fill.g, 0.001),
			shade.b / maxf(fill.b, 0.001), (shadow as Color).a))
	mi.set_surface_override_material(surface, material)


## Mane and tail in one blonde: every texel of a textured hair maps to the same colour (the
## texture still gives the cut-out its shape); an untextured one takes it as its fill.
func _one_colour_hair(mi: MeshInstance3D, surface: int) -> void:
	var active := mi.get_active_material(surface) as ShaderMaterial
	if active == null or active.get_meta("reckless_hair", false): return
	var material := active.duplicate() as ShaderMaterial
	material.set_meta("reckless_hair", true)
	var alpha := 1.0
	var current: Variant = material.get_shader_parameter("color")
	if current is Color: alpha = (current as Color).a
	var fill := Color(hair_color, alpha)
	if material.get_shader_parameter("base_texture") != null:
		material.set_shader_parameter("replace_texture_palette", true)
		material.set_shader_parameter("texture_palette_source_a", Color.BLACK)
		material.set_shader_parameter("texture_palette_source_b", Color.WHITE)
		material.set_shader_parameter("texture_palette_a", hair_color)
		material.set_shader_parameter("texture_palette_b", hair_color)
		fill = Color(1.0, 1.0, 1.0, alpha)
	material.set_shader_parameter("color", fill)
	var shadow: Variant = material.get_shader_parameter("shadow_color")
	if shadow is Color and (shadow as Color).a > 0.0:
		material.set_shader_parameter("shadow_color", Color(_shade_of(hair_color), (shadow as Color).a) if fill == Color(hair_color, alpha) else Color(_shade_of(Color.WHITE), (shadow as Color).a))
	mi.set_surface_override_material(surface, material)
