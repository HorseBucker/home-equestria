extends "res://world/characters/background/background_pony.gd"
## Sgt. Reckless: an ordinary background resident with her own markings and one-colour hair.
##
## Markings: four stockings and a blaze, painted on the body's and the head's UVs by
## tools/mods/sgt_reckless/paint_coat.py, 1024 px each:
##   textures/body_marks.png  a grey mask (white where the stockings are). The body's coat shader
##                            (cel-shader-base) colours it with its two-colour palette
##                            (replace_texture_palette: black -> her coat, white -> MARK), the way the
##                            game recolours hair;
##   textures/head_coat.png   her head coat with the blaze, in colour: the head's coat shader
##                            (cel-shader-occlusion) has no palette.
## Nothing is built when she loads, and the two add about 5.5 MB (1.0.0 baked two 2048 px coats at
## load: about 45 MB and a hitch when she appeared). Each coat material gets a white fill and her
## coat's shade ratio, as the shader multiplies its texture by both.
##
## Hair: a mane on Amethyst Star's rig and tail (hair/reckless_<mane>.scn, built by
## tools/mods/sgt_reckless/build_hair.gd), recoloured to one blonde here.

const BODY_MARKS := preload("res://mods/sgt_reckless/textures/body_marks.png")
const HEAD_COAT := preload("res://mods/sgt_reckless/textures/head_coat.png")
## Her mane and tail, all one colour.
@export var hair_color := Color("fbf1b4")
## The marking colour: warm cream, between her two reference pictures.
const MARK := Color("eee4dc")


func _apply_show_shading(model: Node) -> void:
	super._apply_show_shading(model)
	var meshes: Array = [model] if model is MeshInstance3D else model.find_children("*", "MeshInstance3D", true, false)
	for node: Variant in meshes:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mesh_name := String(mi.name)
		if mesh_name.begins_with("MareBody"):
			for surface in mi.mesh.get_surface_count(): _coat_texture(mi, surface, BODY_MARKS, true)
		elif mesh_name == "Head":
			# The drawn eyelids take the head's fill once (openpony_mare.gd _ready_show_lid): let
			# them read her plain coat before the head's fill turns white.
			if head != null and not bool(head.get("_lid_coat_ready")) and head.has_method("_ready_show_lid"):
				head.call("_ready_show_lid")
			for surface in mi.mesh.get_surface_count():
				var source: Material = mi.mesh.surface_get_material(surface)
				if source == null: continue
				var part := source.resource_name
				if part.ends_with(" Head") or part.ends_with(" Snout"): _coat_texture(mi, surface, HEAD_COAT, false)
		elif identity != null and mesh_name.begins_with(identity.hair_prefix + "Devkit"):
			for surface in mi.mesh.get_surface_count(): _one_colour_hair(mi, surface)


## The coat material of one surface, on a copy: her texture, a white fill and her shade ratio. A
## `mask` is coloured by the shader's palette (her coat for black, MARK for white; the source axis is
## black to red, so a mask read as one grey channel or as three blends alike).
func _coat_texture(mi: MeshInstance3D, surface: int, texture: Texture2D, mask: bool) -> void:
	var active := mi.get_active_material(surface) as ShaderMaterial
	if active == null or active.get_shader_parameter("base_texture") == texture: return
	var material := active.duplicate() as ShaderMaterial
	material.set_shader_parameter("base_texture", texture)
	if mask:
		material.set_shader_parameter("replace_texture_palette", true)
		material.set_shader_parameter("texture_palette_source_a", Color.BLACK)
		material.set_shader_parameter("texture_palette_source_b", Color(1.0, 0.0, 0.0))
		material.set_shader_parameter("texture_palette_a", Color(coat_fill(), 1.0))
		material.set_shader_parameter("texture_palette_b", MARK)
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
