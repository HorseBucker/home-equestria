extends CompositorEffect
## Where the last frame showed the sky: a small picture (bc_mask, 160 x 90 tiles), made from the player's own
## camera's depth. The sky's half-size cloud pass is drawn before anything else, with no idea of the walls,
## roofs and hills that will stand in front of it, so clouds nobody could see cost as much as those overhead.
## With this it leaves out the directions that were hidden a moment ago and marks them; where one shows after
## all (somebody stepped aside, a door opened) the overlay draws that cloud in the same frame (clouds_code.gd
## MASK_*). So a stale tile costs a little time, never a hole.
##
## In VR one picture serves both eyes: the tiles lie on the lens the engine puts around the two, and a tile is
## hidden only where neither eye saw the sky. So the eyes always agree, and what one sees past a near wall's
## edge and the other doesn't is never left out.
##
## The row under the tiles holds what it was taken with: the eye, and the camera's axes and lens. Under that,
## for the overlay, 160 x 90 more for each eye: what the engine's fogs did to the marks of this frame, tile by
## tile of that eye's own view.
## (Not uniforms: every write to the sky's material re-renders the reflection map.)
## Forward+ only: Mobile's half-size buffer can't hold the mark.

const TILES := Vector2i(160, 90)
const CODE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D depth_tex[2];
layout(set = 0, binding = 1, rgba32f) uniform restrict writeonly image2D out_tex;
layout(set = 0, binding = 2, rgba32f) uniform restrict writeonly image2D used_tex;
layout(set = 0, binding = 3) uniform sampler2D half_tex[2];
// eye: from a place on the tiles to the same direction's place in that eye's view (over its z).
layout(set = 0, binding = 4, std430) restrict readonly buffer Params { vec4 row[5]; vec4 eye[6]; int eyes; } p;
const ivec2 TILES = ivec2(160, 90);
void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (at.y == TILES.y && at.x < 5) imageStore(out_tex, at, p.row[at.x]);
	if (at.x >= TILES.x || at.y >= TILES.y) return;
	// Any sky in this tile or within two tiles' width of it? (Depth 0, reversed: nothing there. The width is
	// for what moves in a frame.) Pairs of pixels a few apart, each row and column of them set off from the
	// last: a gap a pixel wide right through is met somewhere along it.
	float seen = 0.0;
	bool looked = false;
	for (int e = 0; e < p.eyes && seen == 0.0; e++) {
		mat3 to_eye = mat3(p.eye[e * 3].xyz, p.eye[e * 3 + 1].xyz, p.eye[e * 3 + 2].xyz);
		// (In two eyes' views a tile may lie outside one of them: that eye has no say.)
		vec3 mid = to_eye * vec3((vec2(at) + 0.5) / vec2(TILES), 1.0);
		vec2 out_by = abs(mid.xy / mid.z - 0.5) - 0.5;
		if (mid.z <= 0.0 || max(out_by.x, out_by.y) > 0.02) continue;
		looked = true;
		vec2 px = 1.0 / vec2(textureSize(depth_tex[e], 0));
		for (int y = 0; y < 12 && seen == 0.0; y++) for (int x = 0; x < 12; x++) {
			vec2 off = fract(vec2(y, x) * (5.0 / 12.0) + 0.04);
			vec3 uv = to_eye * vec3((vec2(at) - 2.0 + (vec2(x, y) + off) * (5.0 / 12.0)) / vec2(TILES), 1.0);
			vec4 d = textureGather(depth_tex[e], clamp(uv.xy / uv.z, px, 1.0 - px), 0);
			if (min(min(d.x, d.y), min(d.z, d.w)) <= 0.0) { seen = 1.0; break; }
		}
	}
	if (!looked) seen = 1.0;
	imageStore(out_tex, at, vec4(seen));
	// The sky's half-size clouds of this frame: the engine laid its fogs over the marks as over the clouds.
	// Every other mark set out black, and what it is now is the fogs' own light; the rest had a green of 1000,
	// and how much of that is left is how much of any colour is.
	for (int e = 0; e < p.eyes; e++) {
		vec4 black = vec4(-1.0);
		float green = -1.0;
		ivec2 whole = textureSize(half_tex[e], 0);
		for (int i = 0; i < 25 && (black.r < 0.0 || green < 0.0); i++) {
			vec4 mark = texelFetch(half_tex[e], min(ivec2((vec2(at) + (vec2(i % 5, i / 5) + 0.5) * 0.2) / vec2(TILES) * vec2(whole)), whole - 1), 0);
			if (mark.a > -999.0) continue;
			if (mark.g < 20.0) black = mark; else green = mark.g;
		}
		vec4 fog = vec4(black.rgb, black.r < 0.0 || green < 0.0 ? -1.0 : (green - black.g) * 0.001);
		imageStore(used_tex, at + ivec2(0, TILES.y * (e + 1) + 1), fog);
	}
}
"""

var texture := Texture2DRD.new()   # for the sky, drawn before this runs: the last frame's
var used := Texture2DRD.new()      # for the overlay, drawn after: the one this frame's sky went by
var ready := false                 # the textures are there
var shared := false               # it runs for every camera in the world: only the one standing here counts
var clouds_in := &"half_texture"   # the engine's name for the picture the sky draws its clouds in (or "quarter_texture")
var eye := Vector3.ZERO
var wide := Vector4.ZERO           # half the lens's width and height a metre ahead, and what it is in pixels at an eye's own density
var _rd: RenderingDevice = null
var _shader := RID()
var _pipe := RID()
var _sampler := RID()
var _out := RID()
var _used := RID()
var _none := RID()
var _params := RID()
var _failed := false
var _push := PackedFloat32Array()


func _init() -> void:
	# After the depth prepass, which has every opaque thing in it (after the opaque pass where that is off).
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE if ProjectSettings.get_setting("rendering/driver/depth_prepass/enable", true) else EFFECT_CALLBACK_TYPE_POST_OPAQUE
	access_resolved_depth = true
	_push.resize(48)


func _render_callback(_type: int, data: RenderData) -> void:
	if _failed or data == null: return
	if _rd == null and not _start():
		_failed = true
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := data.get_render_scene_data()
	if buffers == null or scene == null: return
	var eyes := buffers.get_view_count()
	if eyes < 1 or eyes > 2: return
	var size := buffers.get_internal_size()
	if size.x < 160 or size.y < 90: return
	var at := scene.get_cam_transform()
	if shared and at.origin.distance_to(eye) > 2.0: return
	var lens := scene.get_cam_projection()
	var b := at.basis.orthonormalized()
	_row(0, at.origin, 1.0)
	# (The engine's lens may have its upside down for its pictures: this one's up is up.)
	var up := signf(lens.y.y)
	_row(1, b.x, lens.x.x)
	_row(2, b.y, lens.y.y * up)
	_row(3, b.z, lens.z.x)
	_row(4, Vector3(lens.z.y * up, 0.0, 0.0), 0.0)
	# From the tiles to each eye: a tile's place to its direction (y down there, up here), and that through the
	# eye's own lens. (For one eye it comes out as the same place.)
	var ray := Basis(Vector3(2.0 / lens.x.x, 0.0, 0.0), Vector3(0.0, -2.0 / (lens.y.y * up), 0.0), \
		Vector3((lens.z.x - 1.0) / lens.x.x, (lens.z.y * up + 1.0) / (lens.y.y * up), -1.0))
	for e in eyes:
		var its := scene.get_view_projection(e)
		var turn := Basis()
		for i in 3:
			var c: Vector4 = its[i]
			turn[i] = Vector3((c.x + c.w) * 0.5, (c.w - c.y * up) * 0.5, c.w)
		var to_eye := turn * ray
		for i in 3: _row(5 + e * 3 + i, to_eye[i], 0.0)
	var bytes := _push.to_byte_array()
	bytes.encode_s32(176, eyes)
	var its_own := scene.get_view_projection(0)
	var half := Vector2((1.0 + absf(lens.z.x)) / absf(lens.x.x), (1.0 + absf(lens.z.y)) / absf(lens.y.y))
	wide = Vector4(half.x, half.y, half.x * absf(its_own.x.x) * size.x, half.y * absf(its_own.y.y) * size.y)
	var in_u := RDUniform.new()
	in_u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	in_u.binding = 0
	for e in 2:
		in_u.add_id(_sampler)
		in_u.add_id(buffers.get_depth_layer(mini(e, eyes - 1)))
	var out_u := RDUniform.new()
	out_u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	out_u.binding = 1
	out_u.add_id(_out)
	# (The sky's half-size clouds, by the engine's own name for them. Without them the overlay uses its own fog.)
	var clouds := buffers.has_texture(&"sky_buffers", clouds_in)
	var used_u := RDUniform.new()
	used_u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	used_u.binding = 2
	used_u.add_id(_used)
	var half_u := RDUniform.new()
	half_u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	half_u.binding = 3
	for e in 2:
		half_u.add_id(_sampler)
		half_u.add_id(_none if not clouds else (buffers.get_texture(&"sky_buffers", clouds_in) if eyes == 1 else buffers.get_texture_slice(&"sky_buffers", clouds_in, e, 0, 1, 1)))
	var params_u := RDUniform.new()
	params_u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	params_u.binding = 4
	params_u.add_id(_params)
	var uniform_set := UniformSetCacheRD.get_cache(_shader, 0, [in_u, out_u, used_u, half_u, params_u])
	_rd.buffer_update(_params, 0, bytes.size(), bytes)
	_rd.texture_copy(_out, _used, Vector3.ZERO, Vector3.ZERO, Vector3(TILES.x, TILES.y + 1, 1), 0, 0, 0, 0)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipe)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_dispatch(list, 20, 12, 1)
	_rd.compute_list_end()
	if not ready: _show.call_deferred()


func _row(i: int, v: Vector3, w: float) -> void:
	_push[i * 4] = v.x
	_push[i * 4 + 1] = v.y
	_push[i * 4 + 2] = v.z
	_push[i * 4 + 3] = w


func _start() -> bool:
	var rd := RenderingServer.get_rendering_device()
	if rd == null: return false
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = CODE.strip_edges()
	var spirv := rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_warning("[better_clouds] hidden clouds: no mask (%s)" % spirv.compile_error_compute)
		return false
	_shader = rd.shader_create_from_spirv(spirv, "better_clouds_mask")
	if not _shader.is_valid(): return false
	_pipe = rd.compute_pipeline_create(_shader)
	_sampler = rd.sampler_create(RDSamplerState.new())
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	f.width = TILES.x
	f.height = TILES.y + 1
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	# (Black to begin with: a picture from nowhere, which marks nothing.)
	_out = rd.texture_create(f, RDTextureView.new())
	_none = rd.texture_create(f, RDTextureView.new())
	f.height = TILES.y * 3 + 1
	_used = rd.texture_create(f, RDTextureView.new())
	for rid: RID in [_out, _used, _none]: if rid.is_valid(): rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, 1)
	var zero := _push.to_byte_array()
	_params = rd.storage_buffer_create(zero.size(), zero)
	_rd = rd
	return _params.is_valid() and _pipe.is_valid() and _out.is_valid() and _used.is_valid() and _none.is_valid()


## (On the main thread, once the first picture is made.)
func _show() -> void:
	if ready or not _out.is_valid(): return
	texture.texture_rd_rid = _out
	used.texture_rd_rid = _used
	ready = true


## Everything it made, when the mod goes.
func close() -> void:
	ready = false
	enabled = false
	texture.texture_rd_rid = RID()
	used.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_close_rd)


func _close_rd() -> void:
	_failed = true
	if _rd == null: return
	for rid: RID in [_out, _used, _none, _params, _pipe, _shader, _sampler]:
		if rid.is_valid(): _rd.free_rid(rid)
	_out = RID(); _used = RID(); _none = RID(); _params = RID(); _pipe = RID(); _shader = RID(); _sampler = RID()
	_rd = null
