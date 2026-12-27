extends Node
## Better Clouds: the rain's drops striking bare ground round the player: faint flecks thrown up for a
## moment, on dirt, gravel and paving only (never on grass, wood, roofs or in the pools, which
## have their own rings).
##
## One GPU particle each, worked out where it is drawn; nothing is looked up on the CPU but the paving:
## - Under cover: each asks the rain's own roof map (weather.gd PrecipitationRoofs, kept round the eye by
##   cover.gd) what lies highest at its spot. Only when that is the ground itself does it show, so there
##   are none in houses, carriages or tunnels, or under trees and awnings: just where the drops land.
## - Dirt: the land's own ground types and heights (Terrain3D's maps).
## - Paving (it lies over the land, on meshes): a small map of heights round the eye from rays straight
##   down, a few a frame, and only while there is paving about.
## - Pools: the pool fields of puddles.gd, taken from its text, so they agree with what is drawn. If that
##   text changes past recognition the splashes stay and may also fall in pools.
## Runs while the game's rain emitter does (its "Rain & snow particles" setting, its quality's share of
## the drops, the mod's rain-needs-cloud); hidden and still when dry.

const PUDDLES := preload("res://mods/better_clouds/puddles.gd")
const AMOUNT := 1300             # at full rain, over the whole disc (most fall on grass or roofs: not drawn)
const LIFE := 0.21               # seconds, the first two frames of it finding the ground
const REACH := 18.0              # metres; fainter from a quarter of the way
const LAYER := 1 << 13           # every camera draws it; the pools' mirror leaves it out, with the grass
const CELL := 0.5                # the paving map: metres a cell, cells a side
const CELLS := 80
const RAYS := 24                 # a frame, at most
const NONE := -1.0e6
const PAVING := ["roadbeds", "sunmosaics", "cobble", "paver", "flagstone", "paving"]   # colliders' names
const SEEN := 300                # cells a frame gone through for ones that need a ray
const REDRAWS := [0.25, 1.0, 3.0, 8.0]   # seconds after a jump
const LOOK_EVERY := 0.5            # seconds between looks for paving near by, a few rays each
const LOOK_RAYS := 12

## Taken from the land's own shader (as patched) and from the paving's helpers, with all they call.
const LAND_PARTS := ["bc_dry", "bc_pud_track_bits", "bc_pud_field"]
const STONE_PARTS := ["bc_field", "bc_level"]

const HEAD := """shader_type particles;
render_mode disable_velocity;
#define FRAGMENT_PASS 2
#define DECODE_BLEND(control) (float(control >> 14u & 0xFFu) * 0.003921568627450)
#define DECODE_BASE(control) int(control >> 27u & 0x1Fu)
#define DECODE_OVER(control) int(control >> 22u & 0x1Fu)
uniform vec3 sp_eye;
uniform float sp_reach = 18.0;
uniform vec2 sp_span = vec2(-30.0, 30.0);        // the roof map's bottom and top
uniform highp sampler2DArray _height_maps : filter_nearest, repeat_disable;
uniform highp sampler2DArray _control_maps : filter_nearest, repeat_disable;
uniform float _region_size = 1024.0;
uniform float _region_texel_size = 0.0009765625;
uniform float _vertex_density = 1.0;
uniform int _region_map[1024];
uniform highp sampler2D sp_paving_map : filter_nearest, repeat_enable;   // heights by cell, wrapping round
uniform float sp_paving_on = 0.0;
uniform float sp_cell = 0.5;
uniform float sp_cells = 80.0;

ivec3 get_index_coord(const vec2 uv, const int search) {
	vec2 r = round(uv);
	ivec2 p = ivec2(floor(r * _region_texel_size)) + 16;
	if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, ivec2(32)))) return ivec3(0, 0, -1);
	return ivec3(ivec2(mod(r, _region_size)), _region_map[p.y * 32 + p.x] - 1);
}
uint sp_mix(uint v) { v = (v ^ (v >> 16u)) * 73244475u; v = (v ^ (v >> 16u)) * 73244475u; return v ^ (v >> 16u); }
float sp_rand(inout uint s) { s = sp_mix(s + 2654435769u); return float(s & 65535u) / 65535.0; }

// Bare ground: trail, field dirt, town dirt, gravel, mud, the town's streets, bank mud. Not where the
// other ground blended in is grass.
float sp_bare_id(int id) { return (id == 1 || id == 3 || id == 4 || id == 5 || id == 16 || id == 22 || id == 23) ? 1.0 : 0.0; }
// The land at xz: x its height, y how bare it is (0 grass .. 1), smooth between its corners a
// metre apart; 0 where blades can grow (ground_grass.gdshader: by the nearest corner, from a quarter grass).
vec2 sp_land(vec2 xz) {
	vec2 g = xz * _vertex_density;
	vec2 b = floor(g);
	vec2 f = g - b;
	float h[4];
	float bare[4];
	for (int i = 0; i < 4; i++) {
		ivec3 c = get_index_coord(b + vec2(float(i & 1), float(i >> 1)), FRAGMENT_PASS);
		if (c.z < 0) return vec2(-1.0e6, 0.0);
		h[i] = texelFetch(_height_maps, c, 0).r;
		uint bits = floatBitsToUint(texelFetch(_control_maps, c, 0).r);
		bare[i] = mix(sp_bare_id(DECODE_BASE(bits)), sp_bare_id(DECODE_OVER(bits)), DECODE_BLEND(bits));
	}
	// (A splash's width clear of the grass: every corner that is the nearest one somewhere under it.)
	float w = .12 * _vertex_density;
	for (int i = 0; i < 4; i++) {
		vec2 off = abs(f - vec2(float(i & 1), float(i >> 1)));
		if (max(off.x, off.y) < .5 + w && bare[i] < .77) return vec2(-1.0e6, 0.0);
	}
	return vec2(mix(mix(h[0], h[1], f.x), mix(h[2], h[3], f.x), f.y), mix(mix(bare[0], bare[1], f.x), mix(bare[2], bare[3], f.x), f.y));
}
// The paving's height at xz between the four cells round it, or -1e6 when any of them has none.
float sp_paving(vec2 xz) {
	if (sp_paving_on < .5) return -1.0e6;
	vec2 g = xz / sp_cell - .5;
	vec2 b = floor(g);
	vec2 f = g - b;
	float h[4];
	for (int i = 0; i < 4; i++) {
		vec2 at = mod(b + vec2(float(i & 1), float(i >> 1)), sp_cells);
		h[i] = texelFetch(sp_paving_map, ivec2(at), 0).r;
		if (h[i] < -9.0e5) return -1.0e6;
	}
	return mix(mix(h[0], h[1], f.x), mix(h[2], h[3], f.x), f.y);
}
"""

## Not knowing where the pools stand: anywhere, while there are any.
const NO_POOLS := """
global uniform vec4 bc_puddle;
float sp_pool(vec3 p, float dist, bool stone) { return (bc_puddle.w < .5 || bc_puddle.x < .002) ? 0.0 : 1.0; }
"""

## 1 where a pool stands. (The levels are puddles.gd's, a little lower for its ragged shores.)
const POOLS_HEAD := """
global uniform vec4 bc_puddle;
global uniform vec4 bc_puddle_b;
global uniform sampler2D bc_water_map : filter_nearest, repeat_disable;
global uniform vec4 bc_water_box;
const float bc_pud_detail = 1.0;
"""
const POOLS := """
float sp_pool(vec3 p, float dist, bool stone) {
	if (bc_dry(p) < .5) return 1.0;
	if (bc_puddle.w < .5 || bc_puddle.x < .002) return 0.0;
	if (stone) return step(bc_level() - .03, bc_field(p.xz, dist));
	uint bits = floatBitsToUint(texelFetch(_control_maps, get_index_coord(p.xz * _vertex_density, FRAGMENT_PASS), 0).r);
	float town = mix(DECODE_BASE(bits) == 22 ? 1.0 : 0.0, DECODE_OVER(bits) == 22 ? 1.0 : 0.0, DECODE_BLEND(bits));
	float track = bc_pud_track_bits(uintBitsToFloat(bits));
	float level_ok;
	float d = bc_pud_field(p, track, dist, level_ok);
	float full = mix(.565, .53, clamp(track - town, 0.0, 1.0));
	float level = max(1.35 - bc_puddle.x * (1.35 - full), full + .045) + (1.0 - level_ok) * .6;
	return step(level - .04, d);
}
"""

const BODY := """
void start() {
	uint s = sp_mix(NUMBER + 1u + RANDOM_SEED * 7919u);
	float a = sp_rand(s) * 6.2831853;
	// (Somewhat closer together near by, where they are big enough to see.)
	float r = pow(sp_rand(s), .62) * sp_reach;
	vec3 at = vec3(sp_eye.x + cos(a) * r, sp_span.x + .5, sp_eye.z + sin(a) * r);
	if (sp_rand(s) > AMOUNT_RATIO) ACTIVE = false;
	// Not drawn (no size) until the ground is found; waiting at the bottom of the roof map, under everything.
	TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(at, 1.0));
	VELOCITY = vec3(0.0);
	CUSTOM = vec4(-2.0, sp_rand(s), sp_rand(s), 0.0);   // age (under 0: not placed), seed, size, distance's fade
	COLOR = vec4(1.0);
}

void process() {
	if (CUSTOM.x >= 0.0) {
		CUSTOM.x += DELTA / .14;
		if (CUSTOM.x >= 1.0) ACTIVE = false;
	} else if (CUSTOM.x < -1.5) {
		CUSTOM.x = -1.0;   // (COLLIDED is worked out before start() moves it: true of this place from the next frame.)
	} else if (!COLLIDED) {
		ACTIVE = false;
	} else {
		vec3 p = TRANSFORM[3].xyz;
		// The depth under the roof map's surface, along its normal: how high the highest thing here is.
		// (Godot's height fields give both with the normal pointing down: their signs cancel out.)
		bool ok = abs(COLLISION_NORMAL.y) > .8;
		float top = ok ? p.y - .01 + COLLISION_DEPTH / COLLISION_NORMAL.y : -1.0e6;
		bool stone = false;
		vec2 land = sp_land(p.xz);
		float ground = land.x;
		float pave = sp_paving(p.xz);
		if (pave > land.x - .02) { ground = pave; stone = true; }
		else if (land.y < .77) ok = false;
		// (Rails, sleepers and other low things on dirt: not the ground.)
		if (top < ground - .16 || top > ground + (stone ? .16 : .08)) ok = false;
		p.y = ground + .004;
		float dist = distance(p, sp_eye);
		float fade = 1.0 - smoothstep(sp_reach * .25, sp_reach, dist);   // (far ones only sparkle)
		if (ok && fade > .02 && sp_pool(p, dist, stone) < .5) {
			float size = mix(.7, 1.3, CUSTOM.z);
			TRANSFORM = mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(p, 1.0));
			CUSTOM = vec4(0.0, CUSTOM.y, CUSTOM.z, fade);
		} else ACTIVE = false;
	}
}
"""

## Each: a few flecks thrown up and out from the spot and falling back, and the short tick of the drop
## itself. A card standing toward the eye. In the falling drops' colour (the
## game's), darker and faint: brighter, bigger and higher they looked like hail.
const LOOK := """shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec3 tint = vec3(.78, .84, .95);
uniform float strength = .34;
varying flat vec4 v_c;
void vertex() {
	v_c = INSTANCE_CUSTOM;
	vec3 at = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 to = CAMERA_POSITION_WORLD - at;
	float d = length(to);
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), to + vec3(1e-4, 0.0, 0.0)));
	// (Leaning back a little when looked down on, so it isn't seen edge on.)
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), cross(to / d, side), .55));
	VERTEX = (VIEW_MATRIX * vec4(at + (side * VERTEX.x + up * VERTEX.y) * size, 1.0)).xyz;
	v_c.w *= smoothstep(.35, .9, d);
}
float hash(float n) { return fract(sin(n * 127.1 + v_c.y * 311.7) * 43758.5453); }
void fragment() {
	float t = clamp(v_c.x, 0.0, 1.0);
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);
	float px = max(fwidth(p.y), 1e-4);
	float a = 0.0;
	for (int i = 0; i < 3; i++) {
		float k = float(i);
		float out_v = (hash(k + 1.0) - .5) * 1.7;
		float up_v = mix(.2, .6, hash(k + 11.0));
		vec2 at = vec2(out_v * t, up_v * 4.0 * t * (1.0 - t) + .05);
		vec2 way = normalize(vec2(out_v, up_v * 4.0 * (1.0 - 2.0 * t)) + vec2(1e-4));
		vec2 q = p - at;
		vec2 l = vec2(dot(q, way), dot(q, vec2(-way.y, way.x)));
		// (Never thinner than a pixel, and fainter for it instead.)
		float r = mix(.03, .055, hash(k + 21.0));
		float rr = max(r, px * .7);
		a = max(a, smoothstep(1.0, 0.0, length(l / vec2(rr * 2.4, rr))) * min(1.0, (r * r) / (rr * rr) * 1.4));
	}
	float tick = smoothstep(1.0, .3, length((p - vec2(0.0, .06)) / vec2(.16, max(.05, px)))) * (1.0 - smoothstep(0.0, .35, t));
	ALBEDO = tint * .9;
	ALPHA = max(a * (1.0 - t * t), tick * .5) * strength * v_c.w;
}
"""

var _emitter: GPUParticles3D = null
var _process_mat: ShaderMaterial
var _look_mat: ShaderMaterial
var _pools_from: Shader = null    # the land's shader the pools were taken from
var _pools_taken := false
var _terrain: Object = null
var _maps: Array = []
var _span := Vector2(INF, INF)
var _stop_left := 0.0
var _eye_was := Vector3.INF
var _redraws: Array = []             # still to come, and the time since the jump
var _since := 0.0

var _image: Image
var _texture: ImageTexture
var _owner := PackedInt64Array()     # for each cell of the map: the world cell its height is for
var _around: Array[Vector2i] = []    # the cells within reach of the middle one, nearest first
var _next := 0                       # the one of them to look at next, round and round,
var _left := 0                       # until all have been seen since the last step
var _middle := Vector2i(1 << 30, 0)
var _look_left := 0.0
var _look_turn := 0.0
var _seen_left := 0.0
var _in_town := false


## Each frame, after the rain's own (main.gd _rain_tick). land: the land's shader as patched.
## share: how many of them, 0 to 1.
func tick(weather: Object, roofs: Object, want: bool, land: Shader, delta: float, share: float) -> void:
	var rain: GPUParticles3D = null
	if is_instance_valid(weather) and weather.get("_rain") is GPUParticles3D: rain = weather.get("_rain")
	var cam := get_viewport().get_camera_3d()
	var falling := want and rain != null and rain.emitting and rain.amount_ratio > 0.0 and share > 0.01 and cam != null \
		and roofs is GPUParticlesCollisionHeightField3D and is_instance_valid(roofs) and WorldTerrain.instance != null
	if not falling:
		if _emitter != null and _emitter.visible:
			_emitter.emitting = false
			_stop_left -= delta
			if _stop_left <= 0.0: _emitter.visible = false
		return
	if _emitter == null: _build()
	_stop_left = LIFE * 2.0
	if not _pools_taken or land != _pools_from: _take_pools(land)
	if not _bind_land(): return
	var eye := cam.global_position
	var field := roofs as GPUParticlesCollisionHeightField3D
	_roofs_keep(field, eye, delta)
	var span := Vector2(field.global_position.y - field.size.y * 0.5, field.global_position.y + field.size.y * 0.5)
	if span != _span:
		_span = span
		_process_mat.set_shader_parameter(&"sp_span", span)
	_process_mat.set_shader_parameter(&"sp_eye", eye)
	_emitter.global_position = eye
	_emitter.amount_ratio = clampf(share, 0.0, 1.0)
	if not _emitter.emitting: _emitter.emitting = true
	_emitter.visible = true
	# The falling drops' own colour (the game dims it with the daylight).
	var drops := weather.get("_rain_material") as StandardMaterial3D
	if drops != null:
		var c := drops.albedo_color
		_look_mat.set_shader_parameter(&"tint", Vector3(c.r, c.g, c.b))
	_pave(eye, delta)


## The roof map is drawn when it moves only. After a jump (by train, to another town) that was at times
## before the place had loaded, and it stayed empty until the player walked on: no splashes, and rain
## through the roofs. So it is drawn again a few times. And the game stops it following at each change of the
## weather indoors, where the mod keeps the rain falling outside.
func _roofs_keep(field: GPUParticlesCollisionHeightField3D, eye: Vector3, delta: float) -> void:
	if not field.follow_camera_enabled: field.follow_camera_enabled = true
	if eye.distance_squared_to(_eye_was) > 100.0:
		_redraws = REDRAWS.duplicate()
		_since = 0.0
	_eye_was = eye
	if _redraws.is_empty(): return
	_since += delta
	if _since < float(_redraws[0]): return
	_redraws.pop_front()
	RenderingServer.particles_collision_height_field_update(field.get_base())


func _build() -> void:
	_emitter = GPUParticles3D.new()
	_emitter.name = "RainSplashes"
	_emitter.top_level = true
	_emitter.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_emitter.emitting = false
	_emitter.amount = AMOUNT
	_emitter.lifetime = LIFE
	_emitter.fixed_fps = 0
	_emitter.interpolate = false
	_emitter.local_coords = false
	_emitter.collision_base_size = 0.01
	_emitter.layers = LAYER
	_emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_emitter.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_emitter.visibility_aabb = AABB(Vector3(-REACH, -30, -REACH), Vector3(REACH * 2.0, 40, REACH * 2.0))
	_process_mat = ShaderMaterial.new()
	_process_mat.shader = Shader.new()
	_process_mat.shader.code = HEAD + NO_POOLS + BODY
	_emitter.process_material = _process_mat
	var card := QuadMesh.new()
	card.size = Vector2(0.1, 0.055)
	card.center_offset = Vector3(0.0, 0.0275, 0.0)
	_look_mat = ShaderMaterial.new()
	_look_mat.shader = Shader.new()
	_look_mat.shader.code = LOOK
	card.material = _look_mat
	_emitter.draw_pass_1 = card
	_image = Image.create(CELLS, CELLS, false, Image.FORMAT_RF)
	_image.fill(Color(NONE, 0, 0))
	_texture = ImageTexture.create_from_image(_image)
	_owner.resize(CELLS * CELLS)
	_owner.fill(-1)
	if _around.is_empty(): _list_cells()
	add_child(_emitter)
	_set_steady()


func _set_steady() -> void:
	_process_mat.set_shader_parameter(&"sp_reach", REACH)
	_process_mat.set_shader_parameter(&"sp_cell", CELL)
	_process_mat.set_shader_parameter(&"sp_cells", float(CELLS))
	_process_mat.set_shader_parameter(&"sp_paving_map", _texture)
	_process_mat.set_shader_parameter(&"sp_paving_on", 1.0 if _in_town else 0.0)


## The pool fields out of the land's shader and the paving's helpers; without them (one missing, or the
## result doesn't compile) no splashes while there are puddles.
func _take_pools(land: Shader) -> void:
	_pools_from = land
	_pools_taken = true
	var land_code := land.code if land != null else ""
	var land_parts := _functions(land_code, LAND_PARTS)
	var stone_parts := _functions(PUDDLES.STONE_HELPERS, STONE_PARTS)
	var shader := Shader.new()
	if not land_parts.is_empty() and not stone_parts.is_empty():
		shader.code = HEAD + POOLS_HEAD + land_parts + "\n" + stone_parts + POOLS + BODY
		if shader.get_shader_uniform_list().is_empty(): shader.code = ""
	if shader.code.is_empty():
		shader.code = HEAD + NO_POOLS + BODY
		if not land_code.is_empty(): print("[better_clouds] rain splashes: the puddles' shader has changed; no splashes while there are puddles")
	_process_mat.shader = shader
	_maps = []
	_span = Vector2(INF, INF)
	_set_steady()


## The named functions of code and every one of its functions they call, in its order; "" with one missing.
static func _functions(code: String, wanted: Array) -> String:
	var at := {}   # name: where it starts
	for m: RegExMatch in RegEx.create_from_string("(?m)^\\w+ (\\w+)\\([^;{}]*\\)\\s*\\{").search_all(code):
		# (get_index_coord and such: HEAD has its own.)
		if not HEAD.contains(" %s(" % m.get_string(1)): at[m.get_string(1)] = m.get_start()
	var calls := RegEx.create_from_string("(\\w+)\\s*\\(")
	var found := {}
	var todo := wanted.duplicate()
	while not todo.is_empty():
		var name_: String = todo.pop_back()
		if found.has(name_): continue
		if not at.has(name_): return ""
		var text := _function(code, at[name_])
		found[name_] = text
		for m: RegExMatch in calls.search_all(text):
			if at.has(m.get_string(1)): todo.append(m.get_string(1))
	var parts := PackedStringArray()
	for name_: String in at:
		if found.has(name_): parts.append(found[name_])
	return "\n".join(parts)


## The function starting there, to its closing brace.
static func _function(code: String, from: int) -> String:
	var depth := 0
	for i in range(code.find("{", from), code.length()):
		if code[i] == "{": depth += 1
		elif code[i] == "}":
			depth -= 1
			if depth == 0: return code.substr(from, i + 1 - from)
	return ""


## The land's height and ground type maps (Terrain3D makes new ones as regions load).
func _bind_land() -> bool:
	var terrain: Object = WorldTerrain.instance.get("terrain")
	if terrain == null or not is_instance_valid(terrain): return false
	var data: Object = terrain.get("data")
	if data == null: return false
	var now := [data.call("get_height_maps_rid"), data.call("get_control_maps_rid")]
	if not (now[0] as RID).is_valid() or not (now[1] as RID).is_valid(): return false
	if now == _maps and terrain == _terrain: return true
	_maps = now
	_terrain = terrain
	var mat := _process_mat.get_rid()
	RenderingServer.material_set_param(mat, &"_height_maps", now[0])
	RenderingServer.material_set_param(mat, &"_control_maps", now[1])
	_process_mat.set_shader_parameter(&"_region_map", data.call("get_region_map"))
	var size := float(terrain.get("region_size"))
	_process_mat.set_shader_parameter(&"_region_size", size)
	_process_mat.set_shader_parameter(&"_region_texel_size", 1.0 / size)
	_process_mat.set_shader_parameter(&"_vertex_density", 1.0 / float(terrain.get("vertex_spacing")))
	return true


## The paving's map kept round the eye: cells it hasn't seen yet are looked at a few a frame, nearest first.
func _pave(eye: Vector3, delta: float) -> void:
	var space := _emitter.get_world_3d().direct_space_state
	if space == null: return
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1
	_look_left -= delta
	_seen_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK_EVERY
		_look_turn += 1.0
		for i in LOOK_RAYS:
			var a := (float(i) + _look_turn * 0.382) * TAU / LOOK_RAYS
			var r := REACH * (0.25 + 0.25 * float((i + int(_look_turn)) % 4))
			if _paving_at(space, ray, eye.x + cos(a) * r, eye.z + sin(a) * r, eye.y) > NONE:
				_seen_left = 6.0
				break
	var here := _seen_left > 0.0
	if here != _in_town:
		_in_town = here
		_process_mat.set_shader_parameter(&"sp_paving_on", 1.0 if here else 0.0)
		_middle = Vector2i(1 << 30, 0)
	if not here: return
	var middle := Vector2i(floori(eye.x / CELL), floori(eye.z / CELL))
	var step := (middle - _middle).length_squared()
	if step >= 4:
		_middle = middle
		_left = _around.size()
		# (Carried off somewhere else: none of the old heights hold.)
		if step > 400:
			_next = 0
			_owner.fill(-1)
			_image.fill(Color(NONE, 0, 0))
			_texture.update(_image)
	var rays := RAYS
	var seen := mini(SEEN, _left)
	while seen > 0 and rays > 0:
		seen -= 1
		_left -= 1
		var c := _middle + _around[_next]
		_next = (_next + 1) % _around.size()
		var x := posmod(c.x, CELLS)
		var y := posmod(c.y, CELLS)
		var key := _key(c)
		if _owner[y * CELLS + x] == key: continue
		_owner[y * CELLS + x] = key
		_image.set_pixel(x, y, Color(_paving_at(space, ray, (c.x + 0.5) * CELL, (c.y + 0.5) * CELL, eye.y), 0, 0))
		rays -= 1
	if rays < RAYS: _texture.update(_image)


## The paving's height there when it is the first thing under the sky, else NONE.
func _paving_at(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D, x: float, z: float, y: float) -> float:
	ray.from = Vector3(x, y + 40.0, z)
	ray.to = Vector3(x, y - 15.0, z)
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.8 or not (hit.collider is Node) or not _is_paving(hit.collider): return NONE
	return (hit.position as Vector3).y


func _is_paving(node: Node) -> bool:
	var label := str(node.name).to_lower()
	for word: String in PAVING:
		if label.contains(word): return true
	return false


static func _key(c: Vector2i) -> int:
	return (c.x + (1 << 20)) * (1 << 21) + c.y + (1 << 20)


func _list_cells() -> void:
	var r := CELLS / 2 - 1
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if Vector2(dx, dz).length() <= REACH / CELL + 1.0: _around.append(Vector2i(dx, dz))
	_around.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.length_squared() < b.length_squared())


## The mod switched off or leaving.
func close() -> void:
	if _emitter != null: _emitter.queue_free()
	_emitter = null
