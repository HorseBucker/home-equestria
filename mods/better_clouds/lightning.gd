extends Node
## Better Clouds: lightning. The game's storms flashed one directional light
## a few times with no bolt and nothing in the sky, the same from 250 m or 3 km. Here a storm's
## lightning lives in its clouds:
## - Flashes inside the cloud (most of them): the storm lights up from within, shaped by its own
##   towers and bases (the cloud shader's bc_flash_a/b), in a few flickering pulses. Far storms, on
##   the horizon or still on their way (realistic weather's cells), flicker silently ("heat
##   lightning": thunder carries some 15 km at most).
## - Cloud-to-ground strikes: a faint, branching stepped leader works its way down, then the bright
##   return stroke lights the whole channel, and two to four restrikes flicker down the same main
##   channel (the branches gone) before it fades: the strobing of a real strike. The land lights up
##   from the bolt's side, and the thunder follows at the speed of sound.
## - Now and then, flashes that crawl along under the cloud base in long branching spiders.
## Strikes sit in the storm: inside realistic weather's storm cells, or around you in a storm the
## game picked. The game's own reduced-motion setting gives soft, single pulses instead.
## The game's F3 strike is left as it is.

var mod: Node
## (The lab: false: the game's own flashes).
var enabled := true

const SOUND_SPEED := 343.0
const THUNDER := preload("res://mods/better_clouds/thunder.gd")
const THUNDER_RANGE := 15000.0
const SEE_RANGE := 30000.0
const FLASH_GLOBALS: Array[StringName] = [&"bc_flash_a", &"bc_flash_b"]
## A bolt is made once, when it strikes: a MultiMesh with one strip for each piece of its channel and of the glow
## round it (the strip's two ends and what it is, in place of an instance's transform). The shader turns the strips to
## the eye and gives them their width and light each frame. (Built anew on the CPU every frame a bolt showed, that
## took 1 to 2 ms of each.)
const BOLT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, skip_vertex_transform;
uniform vec3 eye;              // the player's (a mirror's camera sees the same strips)
uniform float top_y = 1e9;     // where the channel comes out of the cloud: it melts into its base
uniform float main_v = 0.0;    // how bright: the main channel (with the glow), the branches
uniform float branch_v = 0.0;
uniform float fade = 1.0;      // with distance
uniform float front = 2.0;     // the leader has come this far down (over 1: all of it)
global uniform vec4 bc_refl;   // the puddles' mirror (puddles.gd): its camera's height in z
varying vec3 at;               // x across the strip (-1..1), y how sharply it falls off, z along a glow strip (0..1)
varying vec4 lit;
varying flat float at_mirror;

float melted(float y, float over) { return 1.0 - smoothstep(top_y - over, top_y, y); }

void vertex() {
	vec3 a = MODEL_MATRIX[0].xyz;
	vec3 b = MODEL_MATRIX[1].xyz;
	float level = MODEL_MATRIX[2].x;     // 0 the main channel, 1 on its branches, -1 a glow strip
	float start = MODEL_MATRIX[2].y;     // how far down the channel it starts (0..1)
	bool mirror = bc_refl.x > 0.0 && abs(CAMERA_POSITION_WORLD.y - bc_refl.z) < .01;
	at_mirror = mirror ? 1.0 : 0.0;
	bool halo = VERTEX.z > .5;           // (each strip twice: the core, and a soft halo just around it)
	vec3 mid = (a + b) * .5;
	float d = distance(eye, mid);
	vec3 side = cross(b - a, mid - eye);
	float v = level < .5 ? main_v : branch_v * (level > 1.5 ? .6 : 1.0);
	bool gone = start > front || dot(side, side) < 1e-6 || (mirror && halo && level > -.5);
	side = normalize(side);
	float across = VERTEX.x;
	float along = VERTEX.y;
	if (level < -.5) {
		// The glow in the rain around the channel, along its smoothed path, each strip a little longer than its
		// piece so that neighbours overlap instead of notching.
		gone = gone || halo;
		vec3 more = (b - a) * .45;
		vec3 p = along < .5 ? a - more : b + more;
		VERTEX = p + side * across * max(70.0, d / 900.0 * 22.0);
		lit = vec4(.6, .62, 1.0, clamp(v * fade * .3 * melted(along < .5 ? a.y : b.y, 200.0), 0.0, 1.0));
		at = vec3(across, 4.5, along);
	} else {
		gone = gone || v < .003;
		// (At least a pixel or two wide however far away: a pixel is about distance / 900 at the usual field of view.)
		// (The puddles' picture has far fewer, and they show it blurred, from five places in it: as wide there as the
		// blur, or the bolt came out as five thin ones side by side.)
		float core = max(2.5 / (level + 1.0), d / 900.0 * 1.3 * (mirror ? 3.5 * clamp(900.0 / VIEWPORT_SIZE.y, 1.0, 5.0) : 1.0));
		vec3 p = along < .5 ? a : b;
		VERTEX = p + side * across * core * (halo ? 3.5 : 1.0);
		lit = vec4(.92, .9, 1.0, clamp(v * fade * (halo ? .9 : 6.0) * melted(p.y, 120.0), 0.0, 1.0));
		at = vec3(across, halo ? 2.0 : 3.0, .5);
	}
	VERTEX = (VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = gone ? vec4(2.0, 2.0, 2.0, 1.0) : PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	// (That picture ends 300 m off: a bolt further away stands at its far end, behind the houses.)
	if (mirror && !gone && POSITION.w > 0.0) POSITION.z = max(POSITION.z, POSITION.w * 1e-6);
}

void fragment() {
	// (A glow strip fades in and out at its ends, which overlap the next's.)
	float ends = smoothstep(0.0, .3, at.z) * smoothstep(1.0, .7, at.z);
	// (The same light either way; its alpha tells the puddles how much of the sky's reflection it stands before.)
	float a = lit.a * exp(-at.x * at.x * at.y) * ends;
	ALBEDO = lit.rgb * (at_mirror > .5 ? 6.0 : 1.0);   // (the pools show at most half of that picture, and blurred)
	ALPHA = a;
}
"""

var _events: Array = []
var thunder: Node
## Seconds between strikes at a storm's full strength (an ordinary thunderstorm overhead: a few
## flashes a minute, about one in three to the ground).
const CG_EVERY := Vector2(25.0, 70.0)
const IC_EVERY := Vector2(10.0, 30.0)
var _cg_in := 8.0
var _ic_in := 4.0
var _bolts: Array[MultiMeshInstance3D] = []   # one for each bolt there has been at once, used again
var _strip: ArrayMesh
var _shader: Shader
var _light: DirectionalLight3D
var _lab_hold := false
var _active := false
var _rng := RandomNumberGenerator.new()
var _told := false


func _ready() -> void:
	_rng.randomize()
	thunder = THUNDER.new()
	thunder.name = "Thunder"
	add_child(thunder)
	for g in FLASH_GLOBALS: RenderingServer.global_shader_parameter_set(g, Vector4.ZERO)
	_shader = Shader.new()
	_shader.code = BOLT_SHADER
	# (One strip, core and halo: x across it, y along it, z which.)
	var points := PackedVector3Array()
	for halo in 2:
		for c: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 0), Vector2(1, 1), Vector2(-1, 1)]: points.append(Vector3(c.x, c.y, halo))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	_strip = ArrayMesh.new()
	_strip.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# (One made ahead, so that its shader is ready before the first strike.)
	_new_bolt().multimesh.instance_count = 1
	_light = DirectionalLight3D.new()
	_light.name = "BetterCloudsLightningLight"
	_light.light_color = Color(0.8, 0.84, 1.0)
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_light.light_cull_mask = 0
	add_child(_light)


func _exit_tree() -> void:
	for g in FLASH_GLOBALS: RenderingServer.global_shader_parameter_set(g, Vector4.ZERO)


## The storms there are now: [{centre (world x, z), radius (m), strength (0..1)}].
func _storms(eye: Vector3) -> Array:
	var out: Array = []
	var cells: Array = mod.get("_fc_cells")
	for c: Vector4 in cells:
		# (Thunderstorm cells are the wide ones; showers are under 3 km across.)
		if c.w > 0.7 and c.z >= 3500.0: out.append({"centre": Vector2(c.x, c.y), "radius": c.z, "strength": smoothstep(0.7, 0.95, c.w)})
	var weather: Node = get_tree().get_first_node_in_group("weather")
	if weather != null and str(weather.get("kind")) in ["storm", "blizzard"]:
		var blend: Variant = weather.get("_blend")
		var f := clampf(float(blend) if blend != null else 1.0, 0.0, 1.0)
		var near := false
		for s: Dictionary in out:
			if (s.centre as Vector2).distance_to(Vector2(eye.x, eye.z)) < float(s.radius): near = true
		if not near and f > 0.3: out.append({"centre": Vector2(eye.x, eye.z), "radius": 6000.0, "strength": smoothstep(0.3, 0.8, f) * (0.35 if str(weather.get("kind")) == "blizzard" else 1.0)})
	return out


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or mod == null: return
	var eye := cam.global_position
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var dreaming: bool = enabled and not _lab_hold and mod.call("_dreaming")
	if dreaming:
		_events.clear()
		thunder.call("hush")
		if weather != null and "_lightning_in" in weather: weather.set("_lightning_in", 30.0)
	var storms: Array = _storms(eye) if enabled and not dreaming else []
	# The game's own flashes wait while these run.
	if enabled and weather != null and not storms.is_empty():
		if "_lightning_in" in weather: weather.set("_lightning_in", 30.0)
		if not _told:
			_told = true
			print("[better_clouds] lightning: %s; thunder %s" % ["the game's own flashes wait" if "_lightning_in" in weather else "the game's own flashes could not be held (it changed)",
				"from the mod's recordings" if thunder.get("_ready_streams") else "from the game's recording"])
	if not _lab_hold and not storms.is_empty():
		var total := 0.0
		for s: Dictionary in storms: total += float(s.strength)
		_cg_in -= delta * total
		_ic_in -= delta * total
		if _cg_in <= 0.0:
			_cg_in = _rng.randf_range(CG_EVERY.x, CG_EVERY.y)
			_spawn("cg", _pick(storms, eye, _facing()), eye)
		if _ic_in <= 0.0:
			_ic_in = _rng.randf_range(IC_EVERY.x, IC_EVERY.y)
			_spawn("spider" if _rng.randf() < 0.12 else "ic", _pick(storms, eye), eye)
	if not _lab_hold:
		for e: Dictionary in _events: e.age = float(e.age) + delta
		_events = _events.filter(func(e: Dictionary) -> bool: return float(e.age) < float(e.life))
	_draw(cam)


## Where the camera looks (compass radians), for half the strikes to the ground: spread evenly
## around you, three in four came down behind or beside the view, seen only as a flash.
func _facing() -> float:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _rng.randf() < 0.5: return INF
	var f := -cam.global_transform.basis.z
	return atan2(f.x, f.z)


## A storm (weighted by strength) and a place in it (toward facing, if given and the storm is there).
func _pick(storms: Array, eye: Vector3, facing := INF) -> Dictionary:
	var total := 0.0
	for s: Dictionary in storms: total += float(s.strength)
	var r := _rng.randf() * total
	var s: Dictionary = storms[0]
	for st: Dictionary in storms:
		r -= float(st.strength)
		if r <= 0.0:
			s = st
			break
	if facing != INF:
		# In view (within 40 degrees of it), if that is still inside the storm.
		var fa := facing + _rng.randf_range(-0.7, 0.7)
		var fd := _rng.randf_range(900.0, 7000.0)
		var fc := Vector2(eye.x, eye.z) + Vector2(sin(fa), cos(fa)) * fd
		if fc.distance_to(s.centre) < float(s.radius): return {"x": fc.x, "z": fc.y}
	# Toward the middle of the storm (its core), a ring of fainter outliers.
	var a := _rng.randf() * TAU
	var d := float(s.radius) * 0.85 * pow(_rng.randf(), 0.7)
	var c: Vector2 = s.centre + Vector2(sin(a), cos(a)) * d
	# (Not right on top of you: the closest few hundred metres.)
	var off := c - Vector2(eye.x, eye.z)
	if off.length() < 350.0: c = Vector2(eye.x, eye.z) + (off.normalized() if off.length() > 1.0 else Vector2(1, 0)) * _rng.randf_range(350.0, 900.0)
	return {"x": c.x, "z": c.y}


func _ground(x: float, z: float) -> float:
	if WorldTerrain.instance == null: return 0.0
	return float(WorldTerrain.instance.height_at(Vector3(x, 0.0, z)))


## Starts a flash: "cg" (cloud to ground), "ic" (inside the cloud) or "spider" (along under the base).
func _spawn(kind: String, at: Dictionary, eye: Vector3, hold_age := -1.0) -> Dictionary:
	var base := float(mod.call("lightning_cloud_base", Vector2(float(at.x), float(at.z))))
	var x := float(at.x)
	var z := float(at.z)
	var ground := _ground(x, z)
	var e := {"kind": kind, "age": 0.0, "pulses": [], "channels": [], "dist": Vector2(x - eye.x, z - eye.z).length()}
	if float(e.dist) > SEE_RANGE: return {}
	var reduced := _reduced_motion()
	match kind:
		"cg":
			var top := Vector3(x, base + 60.0, z)
			var foot := Vector3(x + _rng.randf_range(-250.0, 250.0), ground, z + _rng.randf_range(-250.0, 250.0))
			e.top = top
			e.glow = Vector3(x, base + _rng.randf_range(350.0, 800.0), z)
			e.leader = _rng.randf_range(0.05, 0.11)
			e.channels = _channel(top, foot, 7, 0.0, 0.9)
			e.coarse = _coarse(e.channels)
			# The return stroke, then restrikes down the main channel.
			var t := float(e.leader)
			var n := 1 if reduced else _rng.randi_range(2, 5)
			for i in n:
				var peak := 1.0 if i == 0 else _rng.randf_range(0.45, 0.85)
				var tail := 0.045 if i < n - 1 else _rng.randf_range(0.09, 0.22)   # the last carries on
				e.pulses.append([t, peak, tail])
				t += _rng.randf_range(0.04, 0.11)
			e.life = t + 0.6
			e.strength = 1.0
		"ic":
			e.glow = Vector3(x, base + _rng.randf_range(500.0, 2200.0), z)
			var t := 0.0
			var n := 1 if reduced else _rng.randi_range(1, 4)
			for i in n:
				e.pulses.append([t, _rng.randf_range(0.35, 1.0), _rng.randf_range(0.05, 0.16)])
				t += _rng.randf_range(0.06, 0.2)
			e.life = t + 0.7
			e.strength = _rng.randf_range(0.5, 0.9)
		"spider":
			# Long, nearly level channels just under the base, crawling out from a point.
			var from := Vector3(x, base - _rng.randf_range(20.0, 120.0), z)
			var a := _rng.randf() * TAU
			var to := from + Vector3(sin(a), 0.0, cos(a)) * _rng.randf_range(3000.0, 7000.0) + Vector3(0, _rng.randf_range(-80.0, 40.0), 0)
			e.glow = from.lerp(to, 0.4) + Vector3(0, 400.0, 0)
			e.channels = _channel(from, to, 7, 0.0, 1.4, true)
			e.coarse = _coarse(e.channels)
			e.leader = _rng.randf_range(0.25, 0.5)   # (crawls out slowly)
			var t := float(e.leader) * 0.6
			e.pulses.append([t, 0.8, 0.12])
			if not reduced: e.pulses.append([t + _rng.randf_range(0.1, 0.25), 0.6, 0.2])
			e.top = from
			e.life = t + 1.0
			e.strength = 0.8
	if reduced:
		for p: Array in e.pulses: p[2] = maxf(float(p[2]), 0.25)
	if hold_age >= 0.0: e.age = hold_age
	_events.append(e)
	# The thunder, at the speed of sound (thunder.gd).
	var from: Vector3 = e.glow if kind != "cg" else (e.top as Vector3).lerp(Vector3(x, ground, z), 0.7)
	var d3 := eye.distance_to(from)
	if d3 < THUNDER_RANGE and hold_age < 0.0: _thunder(d3, from - eye, kind == "cg")
	return e


func _thunder(distance: float, toward: Vector3, crack: bool) -> void:
	thunder.call("later", distance / SOUND_SPEED, _thunder_now.bind(distance, toward, crack))


func _thunder_now(distance: float, toward: Vector3, crack: bool) -> void:
	if not enabled or thunder.call("play", distance, toward, crack): return
	# (Without the mod's recordings, the game's own.)
	var weather: Node = get_tree().get_first_node_in_group("weather")
	if weather != null and weather.has_method("_play_thunder"): weather.call("_play_thunder", distance)


func _reduced_motion() -> bool:
	var weather: Node = get_tree().get_first_node_in_group("weather")
	if weather != null and weather.has_method("_setting"): return bool(weather.call("_setting", "access/reduced_motion", false))
	return false


## A branching channel from a to b, as segments [from, to, level (0 the main channel), how far down
## it it starts (0..1, for the leader)]. Midpoint displacement (depth halvings, each pushed aside by
## rough of its length), with branches peeling off the main channel and ending in the air.
func _channel(a: Vector3, b: Vector3, depth: int, start: float, rough: float, level_out := false) -> Array:
	var pts: Array[Vector3] = [a, b]
	var span := a.distance_to(b)
	for k in depth:
		var next: Array[Vector3] = []
		var amp := span * 0.5 * rough / pow(2.0, float(k) * 0.95)
		for i in pts.size() - 1:
			var p: Vector3 = pts[i]
			var q: Vector3 = pts[i + 1]
			var mid := (p + q) * 0.5
			var dir := (q - p).normalized()
			var side := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
			var side2 := dir.cross(side).normalized()
			mid += (side * _rng.randf_range(-1.0, 1.0) + side2 * _rng.randf_range(-1.0, 1.0) * (0.3 if level_out else 1.0)) * amp * 0.5
			next.append(p)
			next.append(mid)
		next.append(pts[pts.size() - 1])
		pts = next
	var out: Array = []
	var n := pts.size() - 1
	for i in n:
		out.append([pts[i], pts[i + 1], 0, start + (1.0 - start) * float(i) / float(n)])
	# Branches: from some points of the main channel, down and out, ending in the air.
	if depth >= 5:
		var count := _rng.randi_range(4, 9) if not level_out else _rng.randi_range(5, 10)
		for j in count:
			var i := _rng.randi_range(1, int(n * 0.85))
			var from: Vector3 = pts[i]
			var main_dir := (b - a).normalized()
			var out_dir := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
			var length := span * _rng.randf_range(0.08, 0.3) * (1.0 - float(i) / float(n) * 0.6)
			var to := from + (main_dir * 0.6 + out_dir * 0.8).normalized() * length
			if not level_out: to.y = maxf(to.y, b.y + 30.0)
			var at := start + (1.0 - start) * float(i) / float(n)
			for seg: Array in _channel(from, to, depth - 3, at, rough * 0.9, level_out):
				seg[2] = int(seg[2]) + 1
				out.append(seg)
	return out


## The main channel every eighth point, for the glow around it (a glow strip on every little
## zigzag overlapped into a fuzzy, hairy fringe).
func _coarse(channels: Array) -> Array:
	var pts: Array = []
	var last: Array = []
	var i := 0
	for seg: Array in channels:
		if int(seg[2]) != 0: continue
		if i % 8 == 0: pts.append([seg[0], seg[3]])
		last = [seg[1], 1.0]
		i += 1
	if not last.is_empty(): pts.append(last)
	return pts


## How bright a flash is at its age (0..1, before its strength): its pulses, each a fast rise and a
## decay (tail seconds).
func _intensity(e: Dictionary, age: float) -> float:
	var v := 0.0
	for p: Array in e.pulses:
		var dt := age - float(p[0])
		if dt < 0.0: continue
		var rise := minf(dt / 0.006, 1.0)
		v = maxf(v, float(p[1]) * rise * exp(-dt / float(p[2])))
	return v


func _new_bolt() -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.name = "BetterCloudsBolt%d" % _bolts.size()
	node.top_level = true
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -60000.0, Vector3.ONE * 120000.0)
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	# (Just before the clouds drawn over the land: main.gd DRAWN.)
	mat.render_priority = 29
	node.material_override = mat
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.mesh = _strip
	_bolts.append(node)
	add_child(node)
	return node


## A bolt's node: one not in use, or a new one, with its strips.
func _bolt_for(e: Dictionary) -> MultiMeshInstance3D:
	var node: MultiMeshInstance3D = null
	for b in _bolts:
		if not _events.any(func(o: Dictionary) -> bool: return o.get("bolt") == b): node = b
	if node == null: node = _new_bolt()
	var coarse: Array = e.get("coarse", [])
	var channels: Array = e.channels
	var data := PackedFloat32Array()
	data.resize((channels.size() + maxi(coarse.size() - 1, 0)) * 12)
	var i := 0
	for seg: Array in channels:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		data[i] = a.x; data[i + 1] = b.x; data[i + 2] = seg[2]
		data[i + 4] = a.y; data[i + 5] = b.y; data[i + 6] = seg[3]
		data[i + 8] = a.z; data[i + 9] = b.z
		i += 12
	for k in coarse.size() - 1:
		var a: Vector3 = coarse[k][0]
		var b: Vector3 = coarse[k + 1][0]
		data[i] = a.x; data[i + 1] = b.x; data[i + 2] = -1.0
		data[i + 4] = a.y; data[i + 5] = b.y; data[i + 6] = coarse[k + 1][1]
		data[i + 8] = a.z; data[i + 9] = b.z
		i += 12
	node.multimesh.instance_count = data.size() / 12
	node.multimesh.buffer = data
	(node.material_override as ShaderMaterial).set_shader_parameter(&"top_y", (e.top as Vector3).y if e.has("top") else 1e9)
	return node


func _draw(cam: Camera3D) -> void:
	var eye := cam.global_position
	# The two brightest glows go to the clouds; the land takes the sum, from the brightest's side.
	var glows: Array = []
	var land := 0.0
	var land_from := Vector3.ZERO
	var land_best := 0.0
	var shown: Array = []
	for e: Dictionary in _events:
		var age := float(e.age)
		var v := _intensity(e, age) * float(e.strength)
		var dist := eye.distance_to(e.glow as Vector3)
		var fade := exp(-dist / 14000.0)
		if v > 0.001:
			glows.append([v * 4.0, e.glow])
			# The land: bright up close, a soft glimmer from storms kilometres away.
			var l := v * clampf(2600.0 / maxf(dist, 300.0), 0.05, 4.0) * (1.0 if e.kind == "cg" else 0.45)
			land += l
			if l > land_best:
				land_best = l
				land_from = e.glow
		if e.channels.is_empty(): continue
		var leading := e.has("leader") and age < float(e.leader)
		var front := clampf(age / float(e.get("leader", 1.0)), 0.0, 1.0)
		var main_v := v
		var branch_v := 0.0
		if leading:
			main_v = 0.12
			branch_v = 0.1
		else:
			# Branches only light with the first stroke, and fade fast.
			var first: Array = e.pulses[0]
			branch_v = float(first[1]) * exp(-maxf(age - float(first[0]), 0.0) / 0.03) * 0.7
			main_v = maxf(v, 0.04 * exp(-maxf(age - float(e.leader), 0.0) / 0.25))
		if main_v < 0.003 and branch_v < 0.003: continue
		if not is_instance_valid(e.get("bolt")): e.bolt = _bolt_for(e)
		var bolt: MultiMeshInstance3D = e.bolt
		shown.append(bolt)
		var mat := bolt.material_override as ShaderMaterial
		mat.set_shader_parameter(&"eye", eye)
		mat.set_shader_parameter(&"main_v", main_v)
		mat.set_shader_parameter(&"branch_v", branch_v)
		mat.set_shader_parameter(&"fade", fade)
		mat.set_shader_parameter(&"front", front if leading else 2.0)
	for bolt in _bolts:
		if bolt.visible != (bolt in shown): bolt.visible = bolt in shown
	glows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	for i in 2:
		var g := Vector4.ZERO
		if i < glows.size():
			var p: Vector3 = glows[i][1]
			g = Vector4(p.x, p.y, p.z, float(glows[i][0]))
		RenderingServer.global_shader_parameter_set(FLASH_GLOBALS[i], g)
	# The flash on the land, from the brightest flash's side (from above, at least 20 degrees).
	if land > 0.002:
		var dir := (eye - land_from).normalized()
		dir.y = minf(dir.y, -0.35)
		dir = dir.normalized()
		_light.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
		_light.light_energy = minf(land, 5.0)
		_light.light_cull_mask = 0xFFFFFFFF
	elif _light.light_cull_mask != 0:
		_light.light_energy = 0.0
		_light.light_cull_mask = 0


## The lab: "kind@metres@bearing@age" (age in seconds, the flash held there), "" to let go.
func lab(spec: String) -> void:
	_events.clear()
	_lab_hold = spec != ""
	if spec == "": return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var eye := cam.global_position
	for one: String in spec.split(";", false):
		var f := one.split("@")
		var a := deg_to_rad(float(f[2]))
		_rng.seed = hash(one)
		# (An age "r<s>": seconds after its first stroke.)
		var rel := f[3].begins_with("r")
		var e := _spawn(f[0], {"x": eye.x + sin(a) * float(f[1]), "z": eye.z + cos(a) * float(f[1])}, eye, float(f[3].substr(1)) if rel else float(f[3]))
		if rel and not e.is_empty(): e.age = float(e.age) + float(e.pulses[0][0])
