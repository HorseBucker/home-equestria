extends Node
## The sky's clouds, drawn a slice a frame (for speed: the march through the layer was the largest
## single cost of a frame, and every frame drew all of it again though the clouds hardly move).
##
## Made by devanon, as a patch for Better Clouds 0.1.0 ("Better Clouds: less work for the graphics card" 1.0.0, in game
## 0.5), and built in here from 0.3.0 on. Changed since: a new picture is aimed where a turn is going (AIM), the picture
## of the whole sky is finer, the view marches through a cut (CUT), and Cloud resolution has its say, and
## the clouds behind walls stay out of it.
##
## Two pictures of the clouds in view, at the size and in the pixels of the sky's own half-size pass.
## One is shown, the other is drawn behind it, one upright slice each frame; when its last slice is
## done the two change places. The sky's pass then reads the picture by direction (SKY_CODE
## bc_pic_at) in place of marching. A whole picture takes about a fifteenth of a second at any frame
## rate, so the clouds cost the same per second whatever the frame rate is.
##
## When: a slice costs the card some half a millisecond before it draws anything, so few slices are cheaper than many. And in
## a frame with a physics step the card waits for the processor. So from some one and a half frames a step on, one slice is drawn for
## each step, in the frame before it: the card draws clouds while the processor does the step (IN_STEPS).
##
## Nothing in it is guessed: every pixel is the same march with the same settings, all slices from
## one moment (the globals of the sky are plain uniforms here). What is a frame or two old:
##  - turning: the picture is read by direction, so it holds still. While the view turns, a picture takes half the time
##    (ROUND_TURNING): the strip that is missing at its side stays narrow. That strip comes from a third picture, a coarse one
##    of the whole sky (WIDE). The sky marched it before, and however narrow it was, the view waited for its longest ray: that
##    alone made every turn cost a millisecond, in every place. And as a new picture is aimed ahead of the turn, an even
##    turn has hardly any such strip.
##  - wind, walking, flying: half of the way is made good (SHIFT_SHARE), and the rest is never more than
##    DRIFT. Faster than that, or near the clouds, the pictures get fewer slices, and then none: the
##    sky marches every frame, as before.
##  - what was hidden behind walls when it was drawn is left out of it (cloud_mask.gd), and marched if it shows after all.
##  - lightning: no picture while a flash lights the clouds.
##  - the sun, the weather, the settings: a picture is never older than two rounds (about 0.14 s).
## Views of their own (the telescope, photographs, mirrors) read it too where it is as fine as they are.
## Not in VR (two eyes), not on the Mobile renderer (its pictures have two bits of alpha).

const PLAYER_VIEW := preload("res://world/player_view.gd")
const IN_STEPS := 1.6     # frames a physics step from which the slices go with the steps (and back under 1.3)
const ROUND := 0.07       # seconds for a whole picture (four slices at 60 frames a second). DRIFT still holds: fast flight gets fewer
const ROUND_TURNING := 0.036  # while the view turns
const TURNS := 0.14       # radians a second from which it turns
const AIM := 1.5          # rounds ahead of the turn a new picture is aimed: it is shown from one round on to two
const AIM_MOST := 0.35    # radians, at most
const CUT := 0.35         # radians in one frame, more than the turn was: another view altogether
const MOST := 14          # slices at most
const EDGE := 16          # pixels round the view, so a slow turn stays inside
const DRIFT := 0.0011     # radians a cloud may lie from its place (the sky's cloud pixel is 0.0017)
const SHIFT_SHARE := 0.5  # of the way for the nearest clouds: the far sheets above hardly move
const FLOOR := 0.15       # the lowest cloud over the layer's base, of its thickness (the bases are lifted)
const NEAREST := 60.0     # metres: nearer to the clouds than this there is no picture
const LANES := 4          # each slice is this many strips over the view, so the slices cost about the same
const STALE := 250000     # microseconds without a frame (a hidden window): a new picture
## The whole sky: all round, and from just under the horizon to the zenith with most of its rows near the horizon. Two of them,
## one above the other: one is read while the other is drawn, a slice now and then in a frame that draws a slice anyway.
const WIDE := Vector2i(2048, 512)
const WIDE_SLICES := 48
const WIDE_AGE := 1500000     # microseconds to the next one while the view turns or walks
const WIDE_STILL := 6000000   # .. and while it stands
const WIDE_EACH := 30000      # microseconds from slice to slice (the very first one: a slice each time)
const WIDE_DRIFT := 0.04      # radians its clouds may have gone
const GLOBALS: Array[StringName] = [&"bc_pic_x", &"bc_pic_y", &"bc_pic_z", &"bc_pic_shift", &"bc_wide"]
## The sky's globals, which are plain uniforms in the picture's shader.
const LIVE: Array[StringName] = [&"sky_time", &"sky_eye", &"sky_cloud_offset", &"sky_cloud_shape", &"bc_cloud_time",
	&"bc_front", &"bc_front_shape", &"bc_cell_a", &"bc_cell_b", &"bc_cell_c", &"bc_cell_d", &"bc_flash_a", &"bc_flash_b"]

## The sky's side. dir: the direction, air: the sky's colour there (what a clear pixel of the march holds).
const SKY_CODE := """
// Better Clouds: the clouds from the picture (cloud_picture.gd, by devanon). False: march.
uniform sampler2D bc_pic_a : filter_linear, repeat_disable;
uniform sampler2D bc_pic_b : filter_linear, repeat_disable;
global uniform vec4 bc_pic_x;       // the shown picture's right (w: half its width a metre ahead; 0: no picture)
global uniform vec4 bc_pic_y;       // up (w: half its height)
global uniform vec4 bc_pic_z;       // forward (w: which of the two)
global uniform vec4 bc_pic_shift;   // how far the clouds have gone since, at the zenith
uniform sampler2D bc_wide_pic : filter_linear, repeat_enable;
global uniform vec4 bc_wide;        // the whole sky: how much farther its clouds have gone (w: 1 upper one, 2 lower one, 0: none)
// The clouds from the coarse picture of the whole sky: for the strip that a turn brings into view.
bool bc_wide_at(vec3 dir, inout vec4 layer) {
	if (bc_wide.w < 0.5) return false;
	vec3 d = normalize(dir + (bc_pic_shift.xyz + bc_wide.xyz) * max(dir.y, 0.0));
	float v = sqrt(clamp((asin(clamp(d.y, -1.0, 1.0)) + 0.02) / 1.5908, 0.0, 1.0));
	float rows = float(textureSize(bc_wide_pic, 0).y) * 0.5;
	vec4 s = textureLod(bc_wide_pic, vec2(atan(d.x, d.z) / 6.2831853 + 0.5, (clamp(v * rows, 0.5, rows - 0.5) / rows + bc_wide.w - 1.0) * 0.5), 0.0);
	layer = s.a > 0.0001 ? vec4(s.rgb / s.a, min(s.a, 1.0)) : vec4(layer.rgb, 0.0);
	return true;
}
vec4 bc_pic_read(vec2 uv) { return bc_pic_z.w < 0.5 ? textureLod(bc_pic_a, uv, 0.0) : textureLod(bc_pic_b, uv, 0.0); }
bool bc_pic_at(vec3 dir, vec3 air, out vec4 layer) {
	layer = vec4(air, 0.0);
	float fine = length(dFdx(dir));
	if (bc_pic_x.w <= 0.0 || dir.y < -0.012) return false;
	vec3 d = dir + bc_pic_shift.xyz * max(dir.y, 0.0);
	float ahead = dot(d, bc_pic_z.xyz);
	if (ahead < 0.01) return false;
	vec2 size = vec2(textureSize(bc_pic_a, 0));
	// A telescope or a large photograph has finer pixels than the picture: that view marches.
	if (fine < 2.0 * bc_pic_x.w / size.x * ahead * ahead * 0.6) return false;
	vec2 p = (vec2(dot(d, bc_pic_x.xyz) / bc_pic_x.w, -dot(d, bc_pic_y.xyz) / bc_pic_y.w) / ahead * 0.5 + 0.5) * size;
	vec2 rim = min(p, size - p);
	float inside = min(rim.x, rim.y) - 2.5;
	if (inside < 0.0) return ahead > 0.3 && bc_wide_at(dir, layer);
	vec2 near = floor(p) + 0.5;
	vec2 off = p - near;
	vec4 s;
	if (max(abs(off.x), abs(off.y)) < 0.02) {
		s = bc_pic_read(near / size);   // pixel on pixel: the march's own value
		if (s.a < 0.0) return false;   // (left out: it was behind something)
	} else {
		// Catmull-Rom (as sharp as the picture) in five reads.
		vec2 c = floor(p - 0.5) + 0.5;
		vec2 f = p - c;
		vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
		vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
		vec2 w3 = f * f * (-0.5 + 0.5 * f);
		vec2 w2 = 1.0 - w0 - w1 - w3;
		vec2 w12 = w1 + w2;
		vec2 t12 = (c + w2 / w12) / size;
		vec2 t0 = (c - 1.0) / size;
		vec2 t3 = (c + 2.0) / size;
		float a = w12.x * w0.y, b = w0.x * w12.y, m = w12.x * w12.y, e = w3.x * w12.y, g = w12.x * w3.y;
		vec4 s0 = bc_pic_read(vec2(t12.x, t0.y)), s1 = bc_pic_read(vec2(t0.x, t12.y)), s2 = bc_pic_read(t12);
		vec4 s3 = bc_pic_read(vec2(t3.x, t12.y)), s4 = bc_pic_read(vec2(t12.x, t3.y));
		if (min(min(min(s0.a, s1.a), min(s2.a, s3.a)), s4.a) < 0.0) return false;
		s = s0 * a + s1 * b + s2 * m + s3 * e + s4 * g;
		s = max(s / (a + b + m + e + g), vec4(0.0));
		// At a thin edge the sharp filter can leave light where there is next to no cloud: a white
		// speck for one frame. There the colour is the plain filter's, which keeps between its pixels.
		vec4 plain = bc_pic_read(p / size);
		if (min(s.a, plain.a) > 0.0001) s.rgb = s.a * mix(plain.rgb / plain.a, s.rgb / s.a, smoothstep(0.05, 0.5, min(s.a, plain.a)));
		else s = vec4(0.0);
	}
	if (s.a > 0.0001) layer = vec4(s.rgb / s.a, min(s.a, 1.0));
	// The last pixels go over into the coarse one. (While the view stands they lie outside it.)
	vec4 far = vec4(air, 0.0);
	if (inside < 8.0 && bc_wide_at(dir, far)) {
		float k = smoothstep(0.0, 8.0, inside);
		float both = mix(far.a, layer.a, k);
		layer = vec4(both > 0.0001 ? mix(far.rgb * far.a, layer.rgb * layer.a, k) / both : air, both);
	}
	return true;
}
"""
const MARCH_OLD := "vec4 layer = volume_cloud_layer(sky_eye, dir, bc_air, sky_time, bc_none ? 0.0 : 1.0e9);"
const MARCH_NEW := """vec4 layer;
		if (bc_none || !bc_pic_at(dir, bc_air, layer)) layer = volume_cloud_layer(sky_eye, dir, bc_air, sky_time, bc_none ? 0.0 : 1.0e9);"""
## The picture's side, after the clouds' code (the sky's globals are plain uniforms there: LIVE).
const PICTURE_TAIL := """
uniform mat3 bc_pic_basis = mat3(1.0);   // the camera's right, up and forward
uniform vec2 bc_pic_tan = vec2(1.0);     // half the picture's width and height, a metre ahead
uniform float bc_pic_wide = 0.0;         // 1: the whole sky (as bc_wide_at reads it)
// Behind a wall or a hill a moment ago (CODE.MASK_CODE bc_behind), and well behind its edge: some way round it too. Left
// out of the picture; where such a spot comes into view all the same, the sky marches it.
bool bc_pic_behind(vec3 dir, vec3 eye) {
	vec4 at = texelFetch(bc_mask, ivec2(0, 90), 0);
	if (at.w < 0.5 || distance(at.xyz, eye) > 0.6) return false;
	vec4 right = texelFetch(bc_mask, ivec2(1, 90), 0);
	vec4 above = texelFetch(bc_mask, ivec2(2, 90), 0);
	vec4 back = texelFetch(bc_mask, ivec2(3, 90), 0);
	float lift = texelFetch(bc_mask, ivec2(4, 90), 0).x;
	vec3 v = vec3(dot(dir, right.xyz), dot(dir, above.xyz), dot(dir, back.xyz));
	if (v.z > -0.01) return false;
	vec2 uv = vec2(right.w * v.x + back.w * v.z, above.w * v.y + lift * v.z) / -v.z * vec2(0.5, -0.5) + 0.5;
	if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) return false;
	ivec2 tile = ivec2(uv * vec2(160.0, 90.0));
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 t = clamp(tile + ivec2(x, y) * 4, ivec2(0), ivec2(159, 89));
			if (texelFetch(bc_mask, t, 0).r >= 0.5) return false;
		}
	}
	return true;
}
void fragment() {
	vec2 at = FRAGCOORD.xy * SCREEN_PIXEL_SIZE * 2.0 - 1.0;
	vec3 rd = normalize(bc_pic_basis * vec3(at.x * bc_pic_tan.x, -at.y * bc_pic_tan.y, 1.0));
	if (bc_pic_wide > 0.5) {
		float v = at.y < 0.0 ? at.y + 1.0 : at.y;
		float el = v * v * 1.5908 - 0.02;
		rd = vec3(sin(at.x * 3.1415927) * cos(el), sin(el), cos(at.x * 3.1415927) * cos(el));
	}
	if (bc_pic_wide < 0.5 && bc_mask_on == 1 && rd.y > -0.02 && bc_pic_behind(rd, sky_eye)) {
		COLOR = vec4(0.0, 0.0, 0.0, -30000.0);   // (so far below zero that any blend with a neighbour is too)
	} else {
		vec4 layer = rd.y > -0.02 ? volume_cloud_layer(sky_eye, rd, bc_over_sky(rd), sky_time, 1.0e9) : vec4(0.0);
		COLOR = vec4(layer.rgb * layer.a, layer.a);
	}
}
"""

var mod: Node                      # main.gd
var on := true                     # (the lab turns it off to compare)
var with_steps := true             # a slice before each physics step; off: one in every frame
var wide_on := true                # the strip that a turn brings in comes from the picture of the whole sky
var aim := AIM
var _wide: SubViewport
var _wide_mat: ShaderMaterial
var _wide_rect: RID
var _wide_sent: Dictionary = {}
var _wide_shown := -1              # which half is read
var _wide_slice := -1              # the last slice drawn of the other
var _wide_seen: Array[Dictionary] = [{}, {}]
var _wide_began := 0
var _wide_next := 0
var _wide_told := Vector4.ZERO
var _axes_was := Basis.IDENTITY
var _turn := 0.0                   # how fast the view turns: radians a second, over the last frames
var _spin := Vector3.ZERO          # .. and round what
var _cut := false                  # it jumped in this frame
var _stepping := false             # the frame rate allows it now
var _by_step := false              # the picture behind is drawn that way
var _step_seen := -1               # the physics step of the last frame
var _step_drawn := -1              # the step after which a slice was drawn
var _plain := 0.004                # seconds of a frame without a step
var _pics: Array[SubViewport] = []
var _strips: Array = []            # for each picture, its strips' canvas items
var _mat: ShaderMaterial
var _names: Array[StringName] = []
var _sent: Dictionary = {}         # uniform -> what the picture's material has
var _bound: ShaderMaterial         # the sky material that has the two textures
var _shown := -1                   # which picture the sky reads (-1: none)
var _back := 0
var _slice := -1                   # the last slice drawn of the one behind (-1: none begun)
var _slices := 0
var _seen: Array[Dictionary] = [{}, {}]   # where each was drawn from
var _told := Vector4.ZERO
var _gap_now := 1000.0
var _last := 0
var _dt := 0.016
## For the F4 page and the lab: slices of the picture now (0: the sky marches each frame).
var slices_now := 0


## code: the picture's shader (main.gd). False: this renderer or shader cannot.
func setup(code: String) -> bool:
	var shader := Shader.new()
	shader.code = code
	for u: Dictionary in shader.get_shader_uniform_list():
		var name := StringName(u.name)
		if not name in LIVE and not String(name).begins_with("bc_pic"): _names.append(name)
	if not &"cloud_steps" in _names: return false
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	for i in 2:
		var vp := SubViewport.new()
		vp.name = "BetterCloudsHalfSky%d" % i   # (the lab counts "BetterCloudsHalf*" in its GPU figures)
		vp.disable_3d = true
		vp.use_hdr_2d = true
		vp.transparent_bg = true
		vp.gui_disable_input = true
		vp.size = Vector2i(64, 64)
		vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER   # each slice stays while the next are drawn
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var strips: Array[RID] = []
		for lane in LANES:
			var rect := ColorRect.new()
			rect.material = _mat
			rect.size = Vector2(1.0, 1.0)   # (_place stretches it over its strip)
			vp.add_child(rect)
			strips.append(rect.get_canvas_item())
		add_child(vp)
		_pics.append(vp)
		_strips.append(strips)
	_wide_mat = ShaderMaterial.new()
	_wide_mat.shader = shader
	_wide_mat.set_shader_parameter(&"bc_pic_wide", 1.0)
	_wide = SubViewport.new()
	_wide.name = "BetterCloudsHalfWide"
	_wide.disable_3d = true
	_wide.use_hdr_2d = true
	_wide.transparent_bg = true
	_wide.gui_disable_input = true
	_wide.size = Vector2i(WIDE.x, WIDE.y * 2)
	_wide.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	_wide.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var strip := ColorRect.new()
	strip.material = _wide_mat
	strip.size = Vector2.ONE
	_wide.add_child(strip)
	_wide_rect = strip.get_canvas_item()
	add_child(_wide)
	return true


func _exit_tree() -> void:
	stop()
	_bound = null


## No picture: the sky marches by itself from this frame on.
func stop() -> void:
	slices_now = 0
	_slice = -1
	for vp in _pics:
		if is_instance_valid(vp) and vp.render_target_update_mode != SubViewport.UPDATE_DISABLED: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _shown == -1: return
	_shown = -1
	RenderingServer.global_shader_parameter_set(&"bc_pic_x", Vector4.ZERO)


## Just before each frame is drawn. sky: the sky controller, paint: its material.
func frame(sky: Node, paint: ShaderMaterial, view: Viewport, cam: Camera3D, flash: bool) -> void:
	var now := Time.get_ticks_usec()
	_dt = lerpf(_dt, clampf(float(now - _last) * 1e-6, 0.0005, 0.1), 0.15)
	var stale := now - _last > STALE
	var gone := float(now - _last) * 1e-6
	_last = now
	var step := Engine.get_physics_frames()
	var stepped := step != _step_seen
	var missed := stepped and _step_drawn != _step_seen   # a step came sooner than expected, its slice was not drawn
	_step_seen = step
	if not stepped: _plain = lerpf(_plain, clampf(gone, 0.0005, 0.1), 0.2)
	var beat := 1.0 / maxf(Engine.physics_ticks_per_second, 1.0)
	_stepping = with_steps and beat / _dt > (1.3 if _stepping else IN_STEPS)
	if stale: _wide_drop()
	if stale or not on or _mat == null or flash or cam == null or cam.projection != Camera3D.PROJECTION_PERSPECTIVE or view.use_xr \
			or is_instance_valid(PLAYER_VIEW.xr_viewport) or sky.process_mode == Node.PROCESS_MODE_DISABLED or not (sky.get("_cloud_offset") is Vector2):
		stop()
		return
	var at := cam.get_global_transform_interpolated()
	_follow(at.basis.orthonormalized(), gone)
	if _cut: stop()   # (marched until there is a picture of the new view)
	var eye := at.origin
	var wind: Vector2 = sky.get("_cloud_offset")
	var base := _value(paint, &"cloud_base", 700.0)
	var gap := _gap(paint, eye, base + _value(paint, &"cloud_thickness", 650.0) * FLOOR)
	if gap < NEAREST:
		stop()
		return
	# How far the shown picture lies off: by the way the eye and the clouds have gone since.
	var scale := SHIFT_SHARE / gap
	_gap_now = gap
	if _shown >= 0:
		var way := _way(_seen[_shown], eye, wind)
		if way.length() * scale > DRIFT: stop()   # (faster than when it was begun, or somewhere else)
		else:
			var shift := Vector4(way.x * scale, way.y * scale, way.z * scale, 0.0)
			if shift != _told:
				_told = shift
				RenderingServer.global_shader_parameter_set(&"bc_pic_shift", shift)
	# The one behind is whole (its last slice was drawn in the frame before): it is shown.
	if _slice >= 0 and _slice >= _slices - 1:
		var way := _way(_seen[_back], eye, wind)
		_slice = -1
		if way.length() * scale > DRIFT: stop()
		else:
			_show(way * scale)
			_back = 1 - _back
	# With the steps: this frame draws a slice when the next one has a step. (Nothing shown yet: at once.)
	if _shown >= 0 and (_by_step if _slice >= 0 else _stepping and _slices_in(beat, sky, eye, scale) >= 2):
		var soon := Engine.get_physics_interpolation_fraction() + _plain / beat >= 1.0
		if not missed and (_step_drawn == step or not soon):
			_rest()
			return
		if not missed: _step_drawn = step
		_by_step = true
	elif _slice < 0: _by_step = false
	if _slice < 0:
		# A new one, in as many slices as let it be shown for a whole round before the clouds are too far from it.
		_slices = _slices_in(beat if _by_step else _dt, sky, eye, scale)
		if _slices < 2 or not _begin(sky, paint, view, cam, at, eye, wind):
			stop()
			return
	_slice += 1
	_place()
	if _pics[_back].render_target_update_mode != SubViewport.UPDATE_ALWAYS: _pics[_back].render_target_update_mode = SubViewport.UPDATE_ALWAYS
	slices_now = _slices
	_wide_frame(sky, paint, eye, wind, scale, now)


## Slices for a new picture when one is drawn every `each` seconds.
func _slices_in(each: float, sky: Node, eye: Vector3, scale: float) -> int:
	return mini(clampi(int((ROUND if _turn < TURNS else ROUND_TURNING) / each), 2, MOST), int(DRIFT / maxf(_speed(sky, eye) * scale * each * 2.0, 1e-7)))


## How fast the view turns now.
func _follow(axes: Basis, gone: float) -> void:
	var step := axes.get_rotation_quaternion() * _axes_was.get_rotation_quaternion().inverse()
	if step.w < 0.0: step = -step
	var by := step.get_angle()
	_cut = by > CUT and by > 2.0 * _turn * gone + 0.2
	if gone <= 0.0 or gone >= 0.1 or _cut:
		_turn = 0.0
		_spin = Vector3.ZERO
	else:
		var ease := clampf(gone / 0.03, 0.05, 1.0)
		_turn = lerpf(_turn, by / gone, ease)
		_spin = _spin.lerp(step.get_axis().normalized() * by / gone if by > 1e-5 else Vector3.ZERO, ease)
	_axes_was = axes


## The view's axes where a turn will have brought it while the picture begun now is shown.
func _ahead(axes: Basis) -> Basis:
	if _turn < TURNS or aim <= 0.0: return axes
	var way := _spin * float(_slices) * (1.0 / maxf(Engine.physics_ticks_per_second, 1.0) if _by_step else _dt) * aim
	var by := minf(way.length(), AIM_MOST)
	return Basis(way.normalized(), by) * axes if by > 1e-4 else axes


## The picture of the whole sky, in a frame that draws a slice of the other. Nothing here is asked in the frames between.
func _wide_frame(sky: Node, paint: ShaderMaterial, eye: Vector3, wind: Vector2, scale: float, now: int) -> void:
	if not wide_on:
		_wide_drop()
		return
	if _wide_slice >= WIDE_SLICES - 1:   # (its last slice was drawn in an earlier frame)
		_wide_shown = 1 - maxi(_wide_shown, 0)
		_wide_slice = -1
	if _wide_shown >= 0 and not _wide_fits(sky, eye, wind, scale): _wide_drop()
	_wide_tell(scale)
	if _wide_slice < 0:
		if _wide_shown >= 0 and now - _wide_began < (WIDE_STILL if _turn < 0.05 and _speed_was < 8.0 else WIDE_AGE): return
		_wide_began = now
		_wide_mat.set_shader_parameter(&"bc_pic_basis", Basis.IDENTITY)
		_hand(_wide_mat, _wide_sent, sky, paint, eye, wind)
		_wide_seen[1 - maxi(_wide_shown, 0)] = {"eye": eye, "wind": wind, "mood": _mood(sky)}
	elif _wide_shown >= 0 and now < _wide_next: return
	_wide_next = now + WIDE_EACH
	_wide_slice += 1
	var each := float(WIDE.x) / WIDE_SLICES
	RenderingServer.canvas_item_set_transform(_wide_rect, Transform2D(Vector2(each, 0.0), Vector2(0.0, WIDE.y), Vector2(each * _wide_slice, WIDE.y * (1 - maxi(_wide_shown, 0)))))
	_wide.render_target_update_mode = SubViewport.UPDATE_ONCE


## Where the shown one's clouds stand now, counted from the other picture's (whose own way the sky adds).
func _wide_tell(scale: float) -> void:
	var told := Vector4.ZERO
	if _wide_shown >= 0 and _shown >= 0:
		var far := _way(_wide_seen[_wide_shown], _seen[_shown].eye, _seen[_shown].wind) * scale
		told = Vector4(far.x, far.y, far.z, 1.0 + _wide_shown)
	if told == _wide_told: return
	_wide_told = told
	RenderingServer.global_shader_parameter_set(&"bc_wide", told)


func _wide_drop() -> void:
	_wide_shown = -1
	_wide_slice = -1
	if _wide_told == Vector4.ZERO: return
	_wide_told = Vector4.ZERO
	RenderingServer.global_shader_parameter_set(&"bc_wide", Vector4.ZERO)


## The light and the weather a picture was drawn in.
func _mood(sky: Node) -> Array:
	return [_sent.get(&"bc_sun_dir", Vector3.UP), float(_sent.get(&"bc_sun_energy", 0.0)), float(_sent.get(&"bc_moon_energy", 0.0)), float(_sent.get(&"daylight", 0.0)), sky.get("_cloud_now")]


## False after a jump in time, place or weather: then that strip is marched until there is a new one.
func _wide_fits(sky: Node, eye: Vector3, wind: Vector2, scale: float) -> bool:
	var of := _wide_seen[_wide_shown]
	if _way(of, eye, wind).length() * scale > WIDE_DRIFT: return false
	var then: Array = of.mood
	var here := _mood(sky)
	if (then[0] as Vector3).distance_to(here[0]) > 0.04 or absf(then[3] - here[3]) > 0.04: return false
	if absf(then[1] - here[1]) > 0.05 * maxf(then[1], 0.4) or absf(then[2] - here[2]) > 0.05 * maxf(then[2], 0.4): return false
	return not (then[4] is Vector3 and here[4] is Vector3) or (then[4] as Vector3).distance_to(here[4]) < 0.05


## No slice in this frame. What the picture behind holds already stays in it.
func _rest() -> void:
	if _pics[_back].render_target_update_mode != SubViewport.UPDATE_DISABLED: _pics[_back].render_target_update_mode = SubViewport.UPDATE_DISABLED


## The clouds' speed past the eye (metres a second), over the frames since it was last asked.
var _eye_was := Vector3.INF
var _eye_usec := 0
var _speed_frame := -1
var _speed_was := 0.0
func _speed(sky: Node, eye: Vector3) -> float:
	# (Asked twice in some frames: the second time the eye would seem to stand still.)
	if _speed_frame == Engine.get_process_frames(): return _speed_was
	_speed_frame = Engine.get_process_frames()
	var usec := Time.get_ticks_usec()
	var gone := float(usec - _eye_usec) * 1e-6
	var speed := eye.distance_to(_eye_was) / maxf(gone, 0.002) if _eye_was.is_finite() and gone < 1.0 else 0.0
	_eye_was = eye
	_eye_usec = usec
	var drift: Variant = sky.get("_cloud_drift_day")
	var wind: Variant = sky.get("_cloud_wind_now")
	_speed_was = speed + (absf(float(wind)) * (drift as Vector2).length() if drift is Vector2 and wind is float else 6.0)
	return _speed_was


## From the eye at the time of a picture to now, with the way the clouds went the other way.
func _way(from: Dictionary, eye: Vector3, wind: Vector2) -> Vector3:
	var gone: Vector2 = wind - (from.wind as Vector2)
	return eye - (from.eye as Vector3) + Vector3(gone.x, 0.0, gone.y)


## The nearest cloud (metres): straight up to the lowest bases, which are raised round the mountain
## city (cloud_city: x and z, the least base, how far out) and come down again further off.
func _gap(paint: ShaderMaterial, eye: Vector3, lowest: float) -> float:
	var up := lowest - eye.y
	if up >= 400.0: return up
	var c: Variant = _of(paint, &"cloud_city")
	if not (c is Vector4) or (c as Vector4).w <= 0.0: return up
	var city := c as Vector4
	var base := _value(paint, &"cloud_base", 700.0)
	var slope := _value(paint, &"cloud_city_slope", 1500.0)
	var lift := maxf(city.z - base, 0.0)
	var out := Vector2(eye.x - city.x, eye.z - city.y).length()
	var best := INF
	for d: float in [0.0, 100.0, 200.0, 350.0, 600.0, 1000.0, 1700.0]:
		var h := maxf(up + lift * (1.0 - smoothstep(city.w, city.w + slope, out + d)), 0.0)
		best = minf(best, sqrt(d * d + h * h))
	return best


func _value(mat: ShaderMaterial, name: StringName, fallback: float) -> float:
	var v: Variant = _of(mat, name)
	return float(v) if v is float or v is int else fallback


## The sky material's value, or its shader's default where the game never set one.
var _defaults: Dictionary = {}
var _defaults_of: Shader
func _of(mat: ShaderMaterial, name: StringName) -> Variant:
	var v: Variant = mat.get_shader_parameter(name)
	if v != null: return v
	if _defaults_of != mat.shader:
		_defaults_of = mat.shader
		_defaults.clear()
	if not _defaults.has(name): _defaults[name] = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), name)
	return _defaults[name]


## A new picture: everything the march reads, as it is now, for all its slices.
func _begin(sky: Node, paint: ShaderMaterial, view: Viewport, cam: Camera3D, at: Transform3D, eye: Vector3, wind: Vector2) -> bool:
	# The sky's own pass for the clouds: half of the 3D view's size, or a quarter (Settings: Cloud resolution).
	var full := Vector2(view.get_texture().get_size())
	var half := Vector2i((full * view.scaling_3d_scale).floor() * (0.5 if mod.get("cloud_full_size") else 0.25)).max(Vector2i(32, 32))
	var size := half + Vector2i(EDGE, EDGE) * 2
	if _bound != paint or _pics[0].size != size:
		stop()
		for vp in _pics: vp.size = size
		# (Written only here: every write to the sky's material redraws its reflection map.)
		_bound = paint
		paint.set_shader_parameter(&"bc_pic_a", _pics[0].get_texture())
		paint.set_shader_parameter(&"bc_pic_b", _pics[1].get_texture())
		paint.set_shader_parameter(&"bc_wide_pic", _wide.get_texture())
	_hand(_mat, _sent, sky, paint, eye, wind)
	var lens := cam.get_camera_projection()
	var wide := Vector2(1.0 / lens.x.x, 1.0 / lens.y.y) * Vector2(size) / Vector2(half)
	var to := _ahead(at.basis.orthonormalized())
	var axes := Basis(to.x, to.y, -to.z)
	_mat.set_shader_parameter(&"bc_pic_basis", axes)
	_mat.set_shader_parameter(&"bc_pic_tan", wide)
	_seen[_back] = {"eye": eye, "wind": wind, "axes": axes, "tan": wide}
	if _pics[_back].render_target_update_mode != SubViewport.UPDATE_ALWAYS: _pics[_back].render_target_update_mode = SubViewport.UPDATE_ALWAYS
	return true


## All that the march reads, as it is now. sent: what this material has already.
func _hand(mat: ShaderMaterial, sent: Dictionary, sky: Node, paint: ShaderMaterial, eye: Vector3, wind: Vector2) -> void:
	for name in _names:
		var value: Variant = _of(paint, name)
		if value == null or sent.get(name) == value: continue
		sent[name] = value
		mat.set_shader_parameter(name, value)
	mat.set_shader_parameter(&"sky_time", sky.get("_sky_time"))
	mat.set_shader_parameter(&"sky_eye", eye)
	mat.set_shader_parameter(&"sky_cloud_offset", wind)
	mat.set_shader_parameter(&"sky_cloud_shape", sky.get("_cloud_now"))
	mat.set_shader_parameter(&"bc_cloud_time", mod.get("_cloud_time"))
	var shown := bool(mod.get("_fc_view_shown")) or str(mod.get("_lab_cell")) != ""
	mat.set_shader_parameter(&"bc_front", mod.get("_fc_front") if shown else Vector4.ZERO)
	mat.set_shader_parameter(&"bc_front_shape", mod.get("_fc_front_shape"))
	var cells: Array = mod.get("_fc_cells")
	for i in 4: mat.set_shader_parameter(LIVE[7 + i], cells[i] if shown else Vector4.ZERO)


## This frame's slice: strips side by side over the whole view, upright, so each has its share of the
## horizon, where the march is longest.
func _place() -> void:
	var size := _pics[_back].size
	var parts := _slices * LANES
	for lane in LANES:
		var i := lane * _slices + _slice
		var from := size.x * i / parts
		var to := size.x * (i + 1) / parts
		RenderingServer.canvas_item_set_transform(_strips[_back][lane], Transform2D(Vector2(to - from, 0.0), Vector2(0.0, size.y), Vector2(from, 0.0)))


func _show(shift: Vector3) -> void:
	var s := _seen[_back]
	var axes: Basis = s.axes
	var wide: Vector2 = s.tan
	_shown = _back
	_pics[_back].render_target_update_mode = SubViewport.UPDATE_DISABLED
	_told = Vector4(shift.x, shift.y, shift.z, 0.0)
	RenderingServer.global_shader_parameter_set(&"bc_pic_x", Vector4(axes.x.x, axes.x.y, axes.x.z, wide.x))
	RenderingServer.global_shader_parameter_set(&"bc_pic_y", Vector4(axes.y.x, axes.y.y, axes.y.z, wide.y))
	RenderingServer.global_shader_parameter_set(&"bc_pic_z", Vector4(axes.z.x, axes.z.y, axes.z.z, float(_back)))
	RenderingServer.global_shader_parameter_set(&"bc_pic_shift", _told)
	if _wide_shown >= 0: _wide_tell(SHIFT_SHARE / maxf(_gap_now, NEAREST))
