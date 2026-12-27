extends CompositorEffect
## How far off each thing in the mirror's picture is (reflect.gd), in metres straight ahead of its
## camera, as a texture (bc_refl_depth). With it a pool at any height finds what it should show: the
## mirror lies at one height, and on a sloping street or bridge (Canterlot's climb 8 in 100) most pools
## lie metres above or below it. Copied from the mirror camera's own depth right after it has drawn.
## Forward+ and Mobile only; ready stays false where it can't run (the pools far off the mirror then fade).

const CODE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D depth_tex;
layout(set = 0, binding = 1, r32f) uniform restrict writeonly image2D out_tex;
layout(push_constant, std430) uniform Params { ivec2 size; float near; float far; float top; float from_above; float pad0; float pad1; } p;
void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (at.x >= p.size.x || at.y >= p.size.y) return;
	float d = texelFetch(depth_tex, at, 0).r;   // (reversed: 1 near, 0 far)
	if (p.from_above > 0.5) {
		// (Blurred a little: a roof's edge in the water isn't cut with a knife.)
		float sum = 0.0;
		for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) sum += texelFetch(depth_tex, clamp(at + ivec2(x, y), ivec2(0), p.size - 1), 0).r;
		imageStore(out_tex, at, vec4(p.top - mix(p.far, p.near, sum / 25.0)));
	} else imageStore(out_tex, at, vec4(p.near * p.far / (d * (p.far - p.near) + p.near)));
}
"""

var texture := Texture2DRD.new()
var ready := false            # the texture holds a picture
var near := 0.05              # the mirror camera's
var far := 300.0
var from_above := false       # roof_map.gd's camera, straight down without perspective: heights instead ..
var top := 0.0                # .. under the camera's own
var _rd: RenderingDevice = null
var _shader := RID()
var _pipe := RID()
var _sampler := RID()
var _out := RID()
var _size := Vector2i.ZERO
var _failed := false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT


func _render_callback(_type: int, data: RenderData) -> void:
	if _failed or data == null: return
	if _rd == null and not _start():
		_failed = true
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null: return
	var size := buffers.get_internal_size()
	if size.x < 8 or size.y < 8: return
	if size != _size: _make_out(size)
	if not _out.is_valid(): return
	var in_u := RDUniform.new()
	in_u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	in_u.binding = 0
	in_u.add_id(_sampler)
	in_u.add_id(buffers.get_depth_layer(0))
	var out_u := RDUniform.new()
	out_u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	out_u.binding = 1
	out_u.add_id(_out)
	var uniform_set := UniformSetCacheRD.get_cache(_shader, 0, [in_u, out_u])
	var push := PackedByteArray()
	push.resize(32)
	push.encode_s32(0, size.x)
	push.encode_s32(4, size.y)
	push.encode_float(8, near)
	push.encode_float(12, far)
	push.encode_float(16, top)
	push.encode_float(20, 1.0 if from_above else 0.0)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipe)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_end()


func _start() -> bool:
	var rd := RenderingServer.get_rendering_device()
	if rd == null: return false
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = CODE.strip_edges()
	var spirv := rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_warning("[better_clouds] puddle reflections: no depth (%s)" % spirv.compile_error_compute)
		return false
	_shader = rd.shader_create_from_spirv(spirv, "better_clouds_reflect_depth")
	if not _shader.is_valid(): return false
	_pipe = rd.compute_pipeline_create(_shader)
	_sampler = rd.sampler_create(RDSamplerState.new())
	_rd = rd
	return _pipe.is_valid()


func _make_out(size: Vector2i) -> void:
	_size = size
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	f.width = size.x
	f.height = size.y
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var old := _out
	_out = _rd.texture_create(f, RDTextureView.new())
	_show.call_deferred(_out, old)


## (On the main thread: the new texture shown, then the old one let go.)
func _show(fresh: RID, old: RID) -> void:
	if fresh != _out: return
	texture.texture_rd_rid = fresh
	ready = fresh.is_valid()
	if old.is_valid(): RenderingServer.call_on_render_thread(_free_rid.bind(old))


func _free_rid(rid: RID) -> void:
	if _rd != null and rid.is_valid(): _rd.free_rid(rid)


## Everything it made, when the mirror goes.
func close() -> void:
	ready = false
	enabled = false
	texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_close_rd)


func _close_rd() -> void:
	if _rd == null: return
	for rid: RID in [_out, _pipe, _shader, _sampler]:
		if rid.is_valid(): _rd.free_rid(rid)
	_out = RID(); _pipe = RID(); _shader = RID(); _sampler = RID()
	_failed = true
	_rd = null
